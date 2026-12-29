"""Instrument a disposable source copy. Abort on source drift, never patch a user's checkout."""
from pathlib import Path
import json
import os
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = ROOT / 'build/resource-profile'


def replace(text, old, new, expected=1):
    if text.count(old) != expected:
        raise ValueError(f'Update profiling point {old!r}, expected {expected} hits')
    return text.replace(old, new)


def mark_before(text, anchor, label):
    indent = anchor[:len(anchor) - len(anchor.lstrip())]
    return replace(text, '\n' + anchor, f'\n{indent}ResourceTrace.mark("{label}")\n{anchor}')


def controller(text):
    start = text.index('    func buildWorkstreamListSnapshot(')
    stop = text.index('    private func handleWorkstreamList(', start)
    body = text[start:stop]
    for anchor, label in [
        ('        let allTmuxSessions =', 'prepare'),
        ('        let classification =', 'tmux'),
        ('        let sample = SystemMetricsCollector.', 'ownership'),
        ('        let callerAncestors =', 'ports'),
        ('        var worktreePathsByProject:', 'ancestors'),
        ('        let targets:', 'inventory'),
        ('        var gitByWorkstreamID:', 'metadata'),
        ('        // Also resolve PR', 'perWorkstream'),
        ('            let registeredWTPaths =', 'attribution'),
        ('        let systemMemory =', 'orphanDetails'),
        ('        let macTorn =', 'pressure'),
        ('        return .success(CLIWorkstreamListData(', 'queue'),
    ]:
        body = mark_before(body, anchor, label)
    body = replace(body, '                    return (ws.id, status)',
                   '''                    if !status.available { ResourceTrace.observed("unavailable") }
                    return (ws.id, status)''')
    return text[:start] + body + text[stop:]


def server(text):
    # Preserve the client's request, policy checks, watch cadence and poll sample settings.
    text = replace(text, 'let response = await self.controller.handle(verifiedRequest)', '''
            let trace = ResourceTrace("read")
            await ResourceTrace.$current.withValue(trace) {
            let response = await self.controller.handle(verifiedRequest)
            ResourceTrace.mark("response")''')
    text = replace(text, '                try? CLIUnixSocketIO.writeLine(encoded, to: fd)\n            }\n        }\n    }\n\n    private func streamWatch', '''
                ResourceTrace.mark("encoding")
                try? CLIUnixSocketIO.writeLine(encoded, to: fd)
            }
            trace.finish()
            }
        }
    }

    private func streamWatch''')
    text = replace(text, '        // Check read permissions before streaming', '''
        let stream = UUID().uuidString
        ResourceTrace.watchers.enter()
        defer { ResourceTrace.watchers.leave() }''')
    for variable, role in [('initial', 'watchInitial'), ('nextResult', 'watchPoll')]:
        name = f'let {variable} = await controller.buildWorkstreamListSnapshot('
        start = text.index(name)
        stop = text.index('guard case', start)
        invocation = text[start + len(f'let {variable} = '):stop].strip()
        text = replace(text, text[start:stop], f'''
            let {role} = ResourceTrace("{role}", stream: stream)
            let {variable} = await ResourceTrace.$current.withValue({role}) {{
                let value = {invocation}
                ResourceTrace.mark("response")
                {role}.finish()
                return value
            }}
            ''')
    return text


def transport(text):
    text = replace(text, 'let fd = try connectSocket(timeoutSeconds: timeoutSeconds)',
                   'let started = DispatchTime.now().uptimeNanoseconds\n        let fd = try connectSocket(timeoutSeconds: timeoutSeconds)')
    return replace(text, 'let lineData = try CLIUnixSocketIO.readLine(from: fd)', r'''let lineData = try CLIUnixSocketIO.readLine(from: fd)
        let cost = DispatchTime.now().uptimeNanoseconds - started
        FileHandle.standardError.write(Data("rpcNs=\(cost)\n".utf8))''')


def inspector(text):
    # Report the difference between process exit and asynchronous stdout drain.
    # Preserve the production timeout values, wait order and returned bytes.
    text = replace(text, '        let process = Process()',
                   '''        let isHeadCheck = args == ["rev-parse", "--verify", "HEAD"]
        let process = Process()''')
    text = replace(text, '            _ = readDone.wait(timeout: .now() + timeout)\n            return lock.withLock { buffer }',
                   '''            let waitResult = readDone.wait(timeout: .now() + timeout)
            let result = lock.withLock { buffer }
            if waitResult == .timedOut {
                ResourceTrace.observed(headSucceeded && result.isEmpty ? "emptyHeadAfterWait" : "otherOutputWait")
            }
            return result''')
    text = replace(text, '        func waitAndCollect(timeout: TimeInterval)',
                   '        func waitAndCollect(timeout: TimeInterval, headSucceeded: Bool = false)')
    text = replace(text, '            process.terminate()', '''            ResourceTrace.observed("processTimeout")
            process.terminate()''')
    return replace(text, '        let collected = collector.waitAndCollect(timeout: 0.5)',
                   '''        let headOK = isHeadCheck && process.terminationStatus == 0
        let collected = collector.waitAndCollect(timeout: 0.5, headSucceeded: headOK)
        if isHeadCheck && !headOK { ResourceTrace.observed("headExitError") }''')


def instrument(path, text):
    if path == 'CLI/DockyardCLIController.swift':
        return controller(text)
    if path == 'CLI/CLIControlServer.swift':
        return server(text)
    if path == 'CLIShared/CLIUnixSocketTransport.swift':
        return transport(text)
    if path == 'CLI/GitInspector.swift':
        text = inspector(text)
    if path == 'CLI/SystemMetricsCollector.swift':
        text = mark_before(text, '        var portsByPID:', 'processes')
    if path == 'GitOperations.swift':
        # DispatchQueue workers do not inherit task-local values.
        keyword = 'DispatchQueue.concurrentPerform(iterations: entries.count) { index in'
        # Freeze the input captured by the nested closure. The existing lock still
        # covers all result writes, and concurrentPerform returns before the read.
        text = replace(text, '        var results = [WorktreeInfo?](repeating: nil, count: entries.count)',
                       '        nonisolated(unsafe) var results = [WorktreeInfo?](repeating: nil, count: entries.count)')
        loop = keyword.replace('index in', '[entries] index in')
        text = replace(text, keyword, f'let parentTrace = ResourceTrace.current\n        {loop}\n            ResourceTrace.$current.withValue(parentTrace) {{')
        write = '            lock.lock()\n            results[index] = info\n            lock.unlock()'
        text = replace(text, write, write + '\n            }')
    tool, count = {
        'GitOperations.swift': ('git', 3),
        'CLI/GitInspector.swift': ('git', 1),
        'CLI/TmuxInspector.swift': ('tmux', 3),
        'CLI/SystemMetricsCollector.swift': ('queue', 1),
    }[path]
    return replace(text, '\n            try process.run()\n',
                   f'\n            try process.run()\n            ResourceTrace.launched("{tool}")\n', count)


def build_info():
    def git(*args):
        return subprocess.check_output(['git', *args], cwd=ROOT, text=True).strip()

    if git('diff', '--name-only', 'HEAD', '--', 'Sources', 'Resources', 'project.yml'):
        raise SystemExit('Commit any tracked product changes before profiling a revision.')
    return {
        'configuration': 'Debug', 'revision': git('rev-parse', 'HEAD'),
        'sources': git('rev-parse', 'HEAD:Sources'), 'ghostty': git('rev-parse', 'HEAD:ghostty'),
        'xcode': subprocess.check_output(['xcodebuild', '-version'], text=True).strip().replace('\n', ' '),
    }


def main():
    ghostty = Path(os.environ.get('DY_PROFILE_GHOSTTY', ROOT / 'ghostty')).resolve()
    pinned = subprocess.check_output(['git', 'rev-parse', 'HEAD:ghostty'], cwd=ROOT)
    if not (ghostty / 'macos/GhosttyKit.xcframework').is_dir() or subprocess.check_output(
        ['git', 'rev-parse', 'HEAD'], cwd=ghostty
    ) != pinned:
        raise SystemExit('Prepare the pinned Ghostty build or set DY_PROFILE_GHOSTTY to that checkout.')
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=OUT) as tmp:
        stage = Path(tmp) / 'source'
        tracked = subprocess.check_output([
            'git', 'ls-files', '-z', '--', 'Sources', 'Tests', 'Resources', 'Localization', 'scripts', 'project.yml'
        ], cwd=ROOT).split(b'\0')
        for raw in filter(None, tracked):
            p = Path(os.fsdecode(raw))
            (stage / p).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / p, stage / p)
        (stage / 'ghostty').symlink_to(ghostty, target_is_directory=True)
        models = stage / 'Sources/Models'
        for name in ['GitOperations.swift', 'CLI/DockyardCLIController.swift', 'CLI/CLIControlServer.swift',
                     'CLI/SystemMetricsCollector.swift', 'CLI/TmuxInspector.swift', 'CLI/GitInspector.swift',
                     'CLIShared/CLIUnixSocketTransport.swift']:
            file = models / name
            file.write_text(instrument(name, file.read_text()))
        shutil.copy2(HERE / 'ResourceTrace.swift', models / 'CLI/ResourceTrace.swift')
        (stage / '.profile-copy').write_text(json.dumps(build_info()))
        dest = OUT / 'source'
        if dest.exists():
            if not (dest / '.profile-copy').is_file() or dest.is_symlink():
                raise SystemExit('Refusing to overwrite an unrecognized build directory.')
            shutil.rmtree(dest)
        stage.rename(dest)


if __name__ == '__main__':
    main()
