"""Run one foreground resource-query case on a disposable macOS fixture."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import platform
from queue import Queue, Empty
import re
import signal
import subprocess as sp
from threading import Thread
import time

from fixture import disposable, require


ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / 'build/resource-profile'
CLIENT = BUILD / 'derived/Build/Products/Debug/Dockyard Debug.app/Contents/Helpers/dy-cli'


def milliseconds(ns):
    return round(ns / 1e6, 3)


def cpu_delta(start, end):
    duration = end['timeNs'] - start['timeNs']
    return {
        'elapsedMs': milliseconds(duration),
        'hostCPU': round((end['serverUs'] - start['serverUs']) * 1e5 / duration, 2),
        'childCPU': round((end['childrenUs'] - start['childrenUs']) * 1e5 / duration, 2),
        'hostRSSMiB': round(end['rss'] / 2**20, 2),
    }


def compact(row):
    return {
        'ms': milliseconds(row['stopNs'] - row['startNs']),
        'phaseMs': {k: milliseconds(v) for k, v in row['phasesNs'].items()},
        'launches': row['launches'], 'gitOutcomes': row['gitOutcomes'], 'sharedGit': row['sharedGit'],
    }


def completed_polls(events, begin, end):
    return [r for r in events if r['kind'] == 'watchPoll' and begin <= r['startNs'] and r['stopNs'] <= end]


def cycle_rates(polls):
    # Compare successive starts per client. These boundaries each include one
    # complete snapshot, diff, write and the natural sleep before the next poll.
    rates = []
    for stream in {r['stream'] for r in polls}:
        events = sorted((r for r in polls if r['stream'] == stream), key=lambda r: r['startNs'])
        require(len(events) >= 2, 'Need two complete idle polls per client')
        elapsed = (events[-1]['startNs'] - events[0]['startNs']) / 1e9
        require(elapsed > 0, 'Non-increasing poll clock')
        launches = sum(sum(r['launches'].values()) for r in events[:-1])
        rates.append(((len(events) - 1) / elapsed, launches / elapsed))
    return {'pollsPerSec': round(sum(v for v, _ in rates), 3),
            'launchesPerSec': round(sum(v for _, v in rates), 3)}


def trace_reader(stream, out):
    try:
        for line in stream:
            out.put(json.loads(line))
    finally:
        out.put(None)


def drain_client(stream, startup):
    try:
        first = stream.readline()
        startup.put(bool(first) and json.loads(first).get('type') == 'snapshot')
        for _ in stream:
            pass  # Discard subsequent events. Never persist snapshots or terminal data.
    except (OSError, ValueError):
        startup.put(False)


def terminate(process, timeout=3):
    try:
        process.wait(timeout=timeout)
    except sp.TimeoutExpired:
        process.kill()
        process.wait()


class Experiment:
    def __init__(self, instance):
        self.fixture = instance
        self.messages = Queue()
        self.watchers = []
        self.watch_log = []
        self.intervals = []
        self.signature = None

    def start(self):
        started = time.monotonic_ns()
        self.server = sp.Popen([BUILD / 'server'], stdin=sp.PIPE, stdout=sp.PIPE, stderr=sp.DEVNULL,
                               cwd=self.fixture.root, env=self.fixture.env)
        Thread(target=trace_reader, args=(self.server.stdout, self.messages), daemon=True).start()
        self.next_message('ready')
        return milliseconds(time.monotonic_ns() - started)

    def next_message(self, kind, timeout=40):
        deadline = time.monotonic() + timeout
        while True:
            try:
                row = self.messages.get(timeout=max(0, deadline - time.monotonic()))
            except Empty:
                raise RuntimeError(f'Missing {kind} trace') from None
            require(row is not None, 'Profiling server exited unexpectedly')
            if row['kind'].startswith('watch'):
                self.watch_log.append(row)
            if row['kind'] == kind:
                return row
            require(row['kind'].startswith('watch'), 'Unexpected trace ordering')

    def stats(self):
        self.server.stdin.write(b'stats\n')
        self.server.stdin.flush()
        return self.next_message('stats')

    def launch_watchers(self, count):
        started = Queue()
        for _ in range(count):
            client = sp.Popen([CLIENT, 'watch', '--sample-ms', '100', '--jsonl'], cwd=self.fixture.root,
                              env=self.fixture.env, stdin=sp.DEVNULL, stdout=sp.PIPE, stderr=sp.DEVNULL)
            self.watchers.append(client)
            Thread(target=drain_client, args=(client.stdout, started), daemon=True).start()
        for _ in range(count):
            require(started.get(timeout=65), 'dy watch did not receive a snapshot')
        require(all(p.poll() is None for p in self.watchers), 'A watcher disconnected')

    def read(self):
        started = time.monotonic_ns()
        proc = sp.run([CLIENT, 'resources', '--sample-ms', '100', '--json'], cwd=self.fixture.root,
                      env=self.fixture.env, stdin=sp.DEVNULL, capture_output=True, timeout=28)
        duration = milliseconds(time.monotonic_ns() - started)
        event = self.next_message('read', timeout=70)
        self.intervals.append((event['startNs'], event['stopNs']))
        row = compact(event)
        row['roundTripMs'] = duration
        if proc.returncode:
            row['error'] = 'clientExit' + str(proc.returncode)
            return row
        envelope = json.loads(proc.stdout)
        require(envelope['ok'], 'CLI returned an error')
        data = envelope['data']
        signature = self.fixture.validate(data)
        if self.signature is None:
            self.signature = signature
        require(signature == self.signature, 'Attribution drifted')
        rpc = re.search(rb'^rpcNs=(\d+)$', proc.stderr, re.MULTILINE)
        require(rpc is not None, 'Uninstrumented CLI')
        rpc_ms = milliseconds(int(rpc[1]))
        row.update(pressure=data['systemMemory']['level'], ipcMs=round(rpc_ms - row['ms'], 3),
                   clientMs=round(duration - rpc_ms, 3))
        if self.fixture.queue:
            queue = data.get('macTorn')
            row['queueResult'] = ('missing' if not queue else 'timeout' if queue.get('summary') == 'timeout'
                                  else 'available' if queue.get('available') else 'unavailable')
        return row

    def run(self, args, result):
        result['stage'] = 'launch'
        result['launchMs'] = self.start()
        result['stage'] = 'warmup'
        result['warmup'] = self.read()
        require('error' not in result['warmup'], 'Warmup failed')
        self.intervals.clear()
        started = self.stats()
        time.sleep(1)
        result['idle'] = cpu_delta(started, self.stats())
        result['stage'] = 'watchers'
        self.launch_watchers(args.watchers)
        begin = self.stats()
        if args.watchers:
            streams = {r['stream'] for r in self.watch_log if r['kind'] == 'watchInitial'}
            require(len(streams) == args.watchers, 'Watch client missing')
            counts = Counter()
            deadline = time.monotonic() + 150
            while min(counts[s] for s in streams) < 2:
                remaining = deadline - time.monotonic()
                require(remaining > 0, 'Watcher poll deadline exceeded')
                poll = self.next_message('watchPoll', timeout=remaining)
                if poll['startNs'] >= begin['timeNs']:
                    counts[poll['stream']] += 1
            observed = self.stats()
            # Approach the next scheduled poll outside the idle measurement.
            # Do not change the app's one-second cadence.
            time.sleep(0.94)
        busy = self.stats()
        result['stage'] = 'reads'
        with ThreadPoolExecutor(max_workers=args.workers) as producer:
            for _ in range(args.reads):
                result['attempted'] += 1
                result['reads'].append(producer.submit(self.read).result())
        result['stage'] = 'summary'
        end = self.stats()
        require(all(p.poll() is None for p in self.watchers), 'A watcher exited during sampling')
        initial = [r for r in self.watch_log if r['kind'] == 'watchInitial']
        require(len(initial) == args.watchers, 'Unexpected watch reconnection')
        polls = completed_polls(self.watch_log, begin['timeNs'], observed['timeNs']) if args.watchers else []
        per_client = Counter(r['stream'] for r in polls)
        require(len(per_client) == args.watchers and all(n >= 2 for n in per_client.values()),
                'Incomplete idle observation')
        result.update(
            attribution={
                'verifiedOwners': len(self.signature),
                'attributedProcesses': len(self.signature),
                'cpuScale': 'single_core_100',
                'listeners': sum(r[2] for r in self.signature),
                'partial': sum(r[3] for r in self.signature),
                'categories': dict(Counter(r[1] for r in self.signature)),
                'partialReasons': dict(Counter(r[4] for r in self.signature if r[4])),
                'useful': sum(r[5] for r in self.signature),
            },
            foreground=cpu_delta(busy, end),
            watchIdle=cpu_delta(begin, observed) if args.watchers else None,
            watchCycles=cycle_rates(polls) if args.watchers else None,
            watchInitial=[compact(r) for r in initial],
            watchPolls=[compact(r) for r in polls],
            pollsByClient=sorted(per_client.values()),
        )

    def add_overlap(self, result):
        # Wait for the final in-flight polls before determining actual overlap.
        for read, (start, stop) in zip(result['reads'], self.intervals):
            read['overlappingWatchers'] = len({
                row['stream'] for row in self.watch_log if row['kind'] == 'watchPoll'
                and row['startNs'] < stop and start < row['stopNs']
            })

    def close(self):
        for client in self.watchers:
            if client.poll() is None:
                client.send_signal(signal.SIGINT)
        for client in self.watchers:
            terminate(client)
        if not hasattr(self, 'server'):
            return None
        started = time.monotonic_ns()
        self.server.stdin.close()
        terminate(self.server, timeout=100)
        duration = milliseconds(time.monotonic_ns() - started)
        require(self.server.returncode == 0, 'Unclean server shutdown')
        while True:
            row = self.messages.get(timeout=5)
            if row is None:
                break
            if row['kind'].startswith('watch'):
                self.watch_log.append(row)
        return duration


def info(*command):
    return sp.check_output(command, cwd=ROOT, text=True).strip()


def platform_info():
    return {
        'model': info('sysctl', '-n', 'hw.model'), 'cpu': info('sysctl', '-n', 'machdep.cpu.brand_string'),
        'ramBytes': int(info('sysctl', '-n', 'hw.memsize')), 'macOS': platform.mac_ver()[0],
        'git': info('git', '--version'), 'tmux': info('tmux', '-V'),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--workers', type=int, default=1, choices=[1], help='foreground request producers')
    parser.add_argument('--visible', type=int, required=True, choices=[3, 10, 20])
    parser.add_argument('--registered', type=int, choices=[70], help='total including main, default visible + 1')
    parser.add_argument('--watchers', type=int, required=True, choices=[0, 1, 3])
    parser.add_argument('--reads', type=int, default=3, choices=range(1, 6))
    parser.add_argument('--queue', action='store_true', help='include optional mac-torn status against the disposable HOME')
    parser.add_argument('--upstream', action='store_true', help='set local origin/HEAD and upstream tracking refs')
    args = parser.parse_args()
    require(CLIENT.is_file() and (BUILD / 'server').is_file(), 'Run build.sh first')
    registered = args.registered or args.visible + 1
    queue = Path.home() / '.local/bin/mac-torn'
    if args.queue:
        require(os.access(queue, os.X_OK), 'Install mac-torn before choosing --queue')
    result = dict(
        stage='fixture', requested=args.reads, attempted=0, reads=[], cleanup=False,
        nice=os.getpriority(os.PRIO_PROCESS, 0),
        build=json.loads((BUILD / 'source/.profile-copy').read_text()),
        visible=args.visible, registered=registered, watchers=args.watchers,
        sampleMs=100, queue=args.queue, upstream=args.upstream,
        platform=platform_info(),
    )
    try:
        with disposable(args.visible, registered, str(queue) if args.queue else '', args.upstream) as fixture:
            experiment = Experiment(fixture)
            try:
                experiment.run(args, result)
            finally:
                result['quitMs'] = experiment.close()
                experiment.add_overlap(result)
            result['stage'] = 'verifyHeads'
            fixture.verify_heads()
            result['headsVerified'] = True
            result['stage'] = 'cleanup'
        del result['stage']
        result['cleanup'] = True
    except (RuntimeError, Empty, OSError, sp.SubprocessError, ValueError, KeyError, KeyboardInterrupt) as error:
        # Keep partial attempts and an anonymous diagnostic. Never emit a command, payload or path.
        result['failure'] = str(error) if type(error) is RuntimeError else type(error).__name__
    result['passed'] = sum('error' not in row for row in result['reads'])
    result['errors'] = result['attempted'] - result['passed']
    print(json.dumps(result, sort_keys=True))
    return int(bool(result['errors'] or 'failure' in result))


if __name__ == '__main__':
    raise SystemExit(main())
