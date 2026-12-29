"""Run one foreground case at a time, with a separate shared-Mac turn per short batch."""
import argparse
import json
import os
from pathlib import Path
import subprocess as sp
import sys
import time

HERE = Path(__file__).resolve().parent
QUEUE = Path.home() / '.local/bin/mac-torn'
OUTPUT = HERE.parents[1] / 'build/resource-profile/results'
PRIMARY = '3-70-0'


def cases():
    cases = {PRIMARY: (3, 70, 0)}
    for active in (3, 10, 20):
        for trees in (active + 1, 70):
            for watchers in (0, 1, 3):
                cases[f'{active}-{trees}-{watchers}'] = (active, trees, watchers)
    return cases


def batch(name, argv, serial):
    command = [sys.executable, '-B', *argv]
    if os.access(QUEUE, os.X_OK):
        turn = ['--serial'] if serial else []
        # Reserve extra room for Git's child processes during short, three-read
        # controls. Larger foreground batches keep the single-worker turn.
        if serial and name in ('10-11-0', '20-21-0', 'upstream', 'queue', 'views-20'):
            turn = ['--estimate-mib', '960']
        elif serial and name in ('3-4-0', 'views-0', 'views-1', 'views-3', 'views-10'):
            turn = ['--small']
        command = [str(QUEUE), *turn, '--', *command]
    env = dict(os.environ, DY_WORKSTREAM=f'dy-r80-{name}')
    result = sp.run(command, cwd=HERE, env=env, stdout=sp.PIPE, text=True)
    if not result.stdout:
        result.check_returncode()
    data = json.loads(result.stdout)
    if result.returncode and not (data.get('errors') or data.get('failure')):
        result.check_returncode()
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('case', choices=['all', 'queue', 'upstream', 'lifecycle', *cases()])
    parser.add_argument('--output', type=Path, default=OUTPUT)
    parser.add_argument('--repeat', type=int, default=1, choices=range(1, 5))
    opts = parser.parse_args()
    output = opts.output.resolve()
    output.mkdir(exist_ok=True, parents=True)
    chosen = list(cases()) if opts.case == 'all' else [opts.case]
    if opts.case == 'all':
        chosen += ['lifecycle', 'upstream']
        if os.access(QUEUE, os.X_OK):
            chosen += ['queue']
    for case in chosen:
        if case == 'lifecycle':
            runs = [(f'views-{n}', ['lifecycle.py', '--workers', '1', '--count', str(n), '--runs', '3'], True)
                    for n in (0, 1, 3, 10, 20)]
        else:
            active, trees, watchers = cases()[PRIMARY if case in ('queue', 'upstream') else case]
            args = ['measure.py', '--workers', '1', '--visible', str(active), '--watchers', str(watchers)]
            if trees == 70:
                args += ['--registered', '70']
            if case in ('queue', 'upstream'):
                args += ['--' + case]
            if case == PRIMARY:
                args += ['--reads', '5']
            # One foreground producer drives each scenario. Reserve a full turn
            # when three streaming clients also contend for the control server.
            runs = [(case, args, watchers <= 1)] * (4 if case == PRIMARY else 1)
        for label, args, serial in runs * opts.repeat:
            print(f'Running {label}', file=sys.stderr, flush=True)
            data = batch(label, args, serial)
            if case == 'lifecycle':
                from measure import platform_info
                data['platform'] = platform_info()
                data['build'] = json.loads((OUTPUT.parent / 'source/.profile-copy').read_text())
            with (output / f'{label}-{time.time_ns()}.json').open('x') as file:
                json.dump(data, file, sort_keys=True)
                file.write('\n')
            if data.get('errors') or data.get('failure'):
                raise SystemExit('Saved failed observations. Review errors before continuing.')


if __name__ == '__main__':
    main()
