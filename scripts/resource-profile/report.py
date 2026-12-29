"""Pool timed reads only. Fail closed on missing coverage, attribution or cleanup."""
from collections import Counter, defaultdict
import argparse
import json
from pathlib import Path

from lifecycle import summary
from matrix import OUTPUT, PRIMARY, cases


VIEW_FIELDS = {
    'surfaces', 'occluded', 'runs', 'passed', 'errors', 'cleanupVerified', 'pressure', 'backingScale',
    'launchMs', 'quitMs', 'idleCPUPercent', 'footprintMiB', 'residentMiB', 'switchMs', 'build', 'platform', 'nice',
}


def label(data):
    case = f"{data['visible']}-{data['registered']}-{data['watchers']}"
    variants = [name for name in ('queue', 'upstream') if data[name]]
    if case not in cases() or (variants and (case != PRIMARY or len(variants) != 1)):
        raise ValueError('Use one sensitivity flag on the primary case only')
    return variants[0] if variants else case


def expected_launches(batch, kind='read', shared=False):
    # This fixture has no orphan sessions. Only an initial watch needs the path
    # inventory (one invocation per reader) and details for unoccupied trees.
    visible = batch['visible']
    launches = {'tmux': 2 + visible}
    if batch['queue']:
        launches['queue'] = 1
    if kind == 'read':
        return launches
    inactive = batch['registered'] - 1 - visible
    inspection, orphan = (7, 2) if batch['upstream'] else (12, 3)
    git = 1 if kind == 'watchInitial' else 0
    if not shared:
        git += visible * inspection
        if kind == 'watchInitial':
            git += inactive * orphan
    if git:
        launches['git'] = git
    return launches


def summarize(batches):
    reads = [r for b in batches for r in b['reads'] if 'error' not in r]
    initial = [r for b in batches for r in b.get('watchInitial', [])]
    polls = [r for b in batches for r in b.get('watchPolls', [])]
    watch_seconds = sum(b['watchIdle']['elapsedMs'] for b in batches if b.get('watchIdle')) / 1e3
    failures = Counter(b['failure'] for b in batches if 'failure' in b)
    failures.update(r['error'] for b in batches for r in b['reads'] if 'error' in r)
    issues = Counter()
    git_outcomes = Counter()
    for b in batches:
        if not b.get('cleanup'):
            issues['cleanup'] += 1
        if b['sampleMs'] != 100 or b['attempted'] != b['requested'] or b['passed'] != len(b['reads']):
            issues['incomplete'] += 1
        if not b.get('headsVerified'):
            issues['verifyHeads'] += 1
        owners = b.get('attribution', {})
        if (owners.get('verifiedOwners'), owners.get('attributedProcesses'), owners.get('listeners')) != (
            b['visible'], b['visible'], 1
        ):
            issues['attribution'] += 1
        counts = b.get('pollsByClient', [])
        if (bool(b['watchers']) != bool(b.get('watchCycles')) or len(counts) != b['watchers'] or any(c < 2 for c in counts)
                or sum(counts) != len(b.get('watchPolls', [])) or len(b.get('watchInitial', [])) != b['watchers']):
            issues['watchCoverage'] += 1
        for read in b['reads']:
            if 'error' not in read and 'overlappingWatchers' not in read:
                issues['incompleteDrain'] += 1
        events = [('read', row) for row in b['reads']]
        for key in ('watchInitial', 'watchPolls'):
            rows = b.get(key, [])
            if rows and not any(r.get('sharedGit') is False for r in rows):
                issues['missingGitOwner'] += 1
            events.extend((key, row) for row in rows)
        if 'warmup' in b:
            events.append(('read', b['warmup']))
        else:
            issues['warmup'] += 1
        for kind, row in events:
            shared = row.get('sharedGit')
            if not isinstance(shared, bool) or (shared and (kind == 'read' or b['watchers'] < 2)):
                issues['invalidSharingTrace'] += 1
            if row.get('gitOutcomes') is None:
                issues['missingGitTrace'] += 1
            elif row['gitOutcomes']:
                git_outcomes.update(row['gitOutcomes'])
                issues['gitInspection'] += 1
            if row['launches'] != expected_launches(b, kind, shared):
                issues['launchCounts'] += 1
            if abs(sum(row['phaseMs'].values()) - row['ms']) > 0.02:
                issues['phaseAccounting'] += 1

    def times(items, keys):
        return {k: summary(r[k] for r in items if r.get(k) is not None) for k in keys}

    def aggregate(items):
        return {
            'n': len(items),
            'serverMs': summary(r['ms'] for r in items),
            'launches': {k: summary(r['launches'].get(k, 0) for r in items) for k in ('git', 'tmux', 'queue')},
            'joinedGitReads': sum(r.get('sharedGit') is True for r in items),
            'phaseMs': times([r['phaseMs'] for r in items], sorted({k for r in items for k in r['phaseMs']})),
        }

    result = {
        'batches': len(batches), 'attempted': sum(b['attempted'] for b in batches), 'passed': len(reads),
        'errors': sum(b['errors'] for b in batches), 'failures': failures, 'issues': issues,
        'pressure': Counter(r['pressure'] for r in reads),
        'gitOutcomes': git_outcomes,
        'batchNice': Counter(b['nice'] for b in batches if 'nice' in b),
        'queueResult': Counter(r['queueResult'] for r in reads if 'queueResult' in r),
        'attribution': [b['attribution'] for b in batches if 'attribution' in b],
        'overlappingWatchers': Counter(r['overlappingWatchers'] for r in reads if 'overlappingWatchers' in r),
        'warmupMs': summary(b['warmup']['roundTripMs'] for b in batches if 'warmup' in b),
        **times(batches, ['launchMs', 'quitMs']),
        **times(reads, ['roundTripMs', 'ipcMs', 'clientMs']),
        **aggregate(reads),
    }
    for key in ('idle', 'foreground', 'watchIdle'):
        result[key] = times([b[key] for b in batches if b.get(key)], ['elapsedMs', 'hostCPU', 'childCPU', 'hostRSSMiB'])
    if watch_seconds:
        result.update(
            watchInitial=aggregate(initial), watchPolls=aggregate(polls),
            watchCycles=times([b['watchCycles'] for b in batches if b.get('watchCycles')],
                               ['pollsPerSec', 'launchesPerSec']),
            pollsByClient=[b['pollsByClient'] for b in batches if 'pollsByClient' in b],
            windowCompletePollsPerSec=round(len(polls) / watch_seconds, 3),
            windowPollLaunchesPerSec=round(sum(sum(p['launches'].values()) for p in polls) / watch_seconds, 3),
        )
    return result


def report(rows, require_complete):
    groups, views = defaultdict(list), defaultdict(list)
    metadata = None
    gaps = []
    for data in rows:
        if 'surfaces' in data:
            if set(data) - VIEW_FIELDS:
                raise ValueError('Unexpected lifecycle field')
            views[str(data['surfaces'])].append(data)
            if data['errors'] or not data['cleanupVerified'] or data['passed'] != data['runs']:
                gaps.append('lifecycle failure')
            continue
        identity = {'build': data['build'], 'platform': data['platform']}
        if metadata is not None and metadata != identity:
            raise ValueError('Do not pool different platforms or builds')
        metadata = identity
        groups[label(data)].append(data)
    if not groups and not views:
        raise ValueError('No observations')
    if metadata and any(v.get(key) != value for group in views.values() for v in group
                        for key, value in metadata.items()):
        raise ValueError('Do not pool different lifecycle and resource builds or platforms')
    totals = {name: summarize(group) for name, group in groups.items()}
    for name, result in totals.items():
        if result['issues'] or result['errors'] or result['failures']:
            gaps.append(f'{name} failed checks')
    if require_complete:
        for name in [*cases(), 'upstream']:
            n = totals.get(name, {}).get('passed', 0)
            if n < (20 if name == PRIMARY else 3):
                gaps.append(f'{name} has only {n} reads')
        for n in ('0', '1', '3', '10', '20'):
            if sum(v['passed'] for v in views.get(n, [])) < 3:
                gaps.append(f'{n} surfaces need three hosts')
    return {'environment': metadata, 'cases': totals, 'lifecycle': views, 'gaps': gaps}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', nargs='?', default=OUTPUT, type=Path)
    parser.add_argument('--require-complete', action='store_true', help='require all core cases and sample counts')
    args = parser.parse_args()
    rows = (json.loads(p.read_text()) for p in sorted(args.directory.glob('*.json')))
    data = report(rows, args.require_complete)
    print(json.dumps(data, sort_keys=True, indent=2))
    return int(bool(data['gaps']))


if __name__ == '__main__':
    raise SystemExit(main())
