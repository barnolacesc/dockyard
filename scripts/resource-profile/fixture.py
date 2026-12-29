"""Disposable, single-repository control plane for the Dockyard resource benchmark."""
from contextlib import contextmanager
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess as sp
import sys
import tempfile
import time
import uuid


def require(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def until(test, seconds=5):
    deadline = time.monotonic() + seconds
    while not test():
        if time.monotonic() >= deadline:
            return False
        time.sleep(0.02)
    return True


def running(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    return True


class Fixture:
    def __init__(self, root, active, registered, queue, upstream):
        self.root = root
        self.repo = root / 'repo'
        self.active = active
        self.registered = registered
        self.ids = [str(uuid.uuid4()) for _ in range(active)]
        self.socket = 'r80-' + uuid.uuid4().hex[:12]
        self.tmux_bin = shutil.which('tmux')
        self.git = shutil.which('git')
        self.queue = queue
        self.upstream = upstream
        self.panes = {}
        self.listener = None
        self.created = False
        require(self.tmux_bin and self.git, 'Install git and tmux first')
        # In particular, never pass through an existing TMUX, Git config, project or agent identity.
        self.env = {
            'HOME': str(root), 'CFFIXED_USER_HOME': str(root), 'TMPDIR': str(root), 'TMUX_TMPDIR': str(root),
            'PATH': ':'.join([str(Path(self.git).parent), '/usr/bin', '/bin', '/usr/sbin', '/sbin']),
            'LANG': 'en_US.UTF-8', 'TERM': 'xterm-256color', 'GIT_CONFIG_NOSYSTEM': '1',
            'GIT_CONFIG_GLOBAL': '/dev/null', 'GIT_TERMINAL_PROMPT': '0',
            'DY_CONTROL_SOCKET': str(root / 'profile.sock'), 'LLVM_PROFILE_FILE': '/dev/null',
        }

    def run(self, *args, check=True, env=None):
        proc = sp.run(args, cwd=self.root, env=env or self.env, stdout=sp.PIPE, stderr=sp.PIPE,
                      stdin=sp.DEVNULL, text=True, timeout=15)
        if check:
            require(proc.returncode == 0, f'Fixture command failed: {Path(args[0]).name} ({proc.returncode})')
        return proc

    def tmux(self, *args, check=True):
        return self.run(self.tmux_bin, '-u', '-L', self.socket, '-f', '/dev/null', *args, check=check,
                        env=dict(self.env, SHELL='/bin/sh'))

    def prepare(self):
        require(0 < self.active < self.registered <= 70, 'Expected visible linked trees plus the main worktree')
        self.run(self.git, 'init', '-q', '-b', 'main', self.repo)
        (self.repo / 'README.md').write_text('Synthetic resource fixture\n')
        self.run(self.git, '-C', self.repo, 'add', 'README.md')
        self.run(self.git, '-C', self.repo, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid',
                 'commit', '-q', '-m', 'Initial commit')
        self.commit = self.run(self.git, '-C', self.repo, 'rev-parse', '--verify', 'HEAD').stdout.strip()
        require(bool(self.commit), 'Missing fixture commit')
        if self.upstream:
            # Local refs exercise upstream lookups without a fetch or a remote server.
            self.run(self.git, '-C', self.repo, 'remote', 'add', 'origin', self.root / 'mirror')
            self.run(self.git, '-C', self.repo, 'update-ref', 'refs/remotes/origin/main', 'HEAD')
            self.run(self.git, '-C', self.repo, 'symbolic-ref', 'refs/remotes/origin/HEAD', 'refs/remotes/origin/main')
        track = ['--track'] if self.upstream else []
        base = 'origin/main' if self.upstream else 'HEAD'
        for index in range(self.registered - 1):
            self.run(self.git, '-C', self.repo, 'worktree', 'add', '-q', *track, '-b', f'work-{index}',
                     self.root / f'tree-{index}', base)
        listing = self.run(self.git, '-C', self.repo, 'worktree', 'list', '--porcelain').stdout
        require(listing.count('worktree ') == self.registered, 'Wrong Git inventory')
        (self.root / 'fixture.json').write_text(json.dumps({
            'ids': self.ids, 'socket': self.socket, 'gitPath': self.git, 'tmuxPath': self.tmux_bin,
            'queuePath': self.queue or '',
        }))
        # One loopback listener with a kernel-assigned port. It never accepts a connection.
        listener = ('import socket,time; s=socket.socket(); s.bind(("127.0.0.1",0)); s.listen(1); '
                    'open("../port","w").write(str(s.getsockname()[1])); time.sleep(600)')
        for index, key in enumerate(self.ids):
            path = self.root / f'tree-{index}'
            command = [sys.executable, '-I', '-c', listener] if index == 0 else ['/bin/sleep', '600']
            self.created = True
            session = self.tmux('new-session', '-d', '-P', '-F', '#{pane_pid}', '-s', f'{self.socket}/{key}/codex',
                                '-e', f'DY_WORKSTREAM_ID={key}', '-e', f'DY_PROJECT_DIR={self.repo}',
                                '-e', f'DY_WORKTREE_DIR={path}', '-c', path, *command)
            self.panes[key] = int(session.stdout.strip())
        require(until(lambda: (self.root / 'port').exists() and (self.root / 'port').stat().st_size), 'No listener')
        self.listener = int((self.root / 'port').read_text())
        require(len(self.tmux('list-sessions', '-F', '#{session_id}').stdout.splitlines()) == self.active,
                'Wrong number of tmux sessions')

    def verify_heads(self):
        # Validate outside the timed interval. Do not retain commit or path data in the result.
        for index in range(self.active):
            head = self.run(self.git, '-C', self.root / f'tree-{index}', 'rev-parse', '--verify', 'HEAD')
            require(head.stdout.strip() == self.commit, 'Active worktree HEAD changed')

    def validate(self, data):
        require(data['sampleIntervalMs'] == 100, 'Wrong sample interval')
        require(data['cpuScale'] == 'single_core_100', 'Wrong CPU scale')
        entries = data['entries']
        require(len(entries) == self.active, 'Wrong entry count')
        roles = []
        for entry in entries:
            key = entry['targetId']
            require(entry['targetKind'] == 'workstream' and key in self.panes, 'Unowned entry')
            resources = entry['resources']
            require(resources['sampleIntervalMs'] == 100, 'Inconsistent sample setting')
            require(resources['cpuScale'] == data['cpuScale'], 'Inconsistent CPU scale')
            require(resources['processCount'] == 1 and
                    [p['pid'] for p in resources['processes']] == [self.panes[key]], 'Wrong process owner')
            expected = [self.listener] if key == self.ids[0] else []
            require(resources['listeningPorts'] == expected, 'Wrong port attribution')
            services = [(s['pid'], s['port'], s['source']) for s in resources['activeServices']]
            require(services == [(self.panes[key], port, 'libproc') for port in expected], 'Wrong service owner')
            reason = resources.get('partialReason')
            require(reason in (None, 'non_tmux_terminal_tabs_may_not_be_tracked'), 'Unexpected partial attribution')
            process = resources['processes'][0]
            roles.append((self.ids.index(key), process['category'], bool(expected), resources['isPartialEstimate'],
                          reason, process['isUsefulWork']))
        require(len(set(r[0] for r in roles)) == self.active, 'Duplicate attribution')
        return sorted(roles)

    def close(self):
        if self.created:
            self.tmux('kill-server', check=False)
            require(until(lambda: all(not running(pid) for pid in self.panes.values())), 'Fixture process left alive')
            require(self.tmux('list-sessions', check=False).returncode != 0, 'Fixture tmux server left alive')


@contextmanager
def disposable(active, registered, queue, upstream=False):
    def interrupted(*_):
        raise KeyboardInterrupt

    original = signal.signal(signal.SIGTERM, interrupted)
    try:
        with tempfile.TemporaryDirectory(prefix='dy-r80-', dir='/tmp') as tmp:
            root = Path(tmp).resolve()
            instance = Fixture(root, active, registered, queue, upstream)
            try:
                instance.prepare()
                yield instance
            finally:
                instance.close()
        require(not root.exists(), 'Fixture directory not removed')
    finally:
        signal.signal(signal.SIGTERM, original)
