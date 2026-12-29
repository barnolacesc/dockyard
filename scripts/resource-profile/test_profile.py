"""Fast fixture-independent checks for the resource profiler and evidence gate."""
import json
from pathlib import Path
import unittest

from fixture import Fixture
from instrument import instrument
from matrix import PRIMARY, cases
from measure import Experiment, completed_polls, cpu_delta, cycle_rates
from report import expected_launches, report


def sample(n=5):
    event = {'gitOutcomes': {}, 'sharedGit': False, 'ms': 1, 'phaseMs': {'inventory': 1}, 'launches': {'tmux': 5}}
    return {
        'build': {'revision': 'one'}, 'platform': {}, 'visible': 3, 'registered': 70, 'watchers': 0,
        'queue': False, 'upstream': False, 'sampleMs': 100, 'cleanup': True, 'headsVerified': True,
        'requested': n, 'attempted': n, 'passed': n, 'errors': 0,
        'attribution': {'verifiedOwners': 3, 'attributedProcesses': 3, 'listeners': 1},
        'warmup': dict(event, roundTripMs=1000),
        'reads': [dict(event, pressure='normal', roundTripMs=t, overlappingWatchers=0) for t in range(1, n + 1)],
    }


class ProfileTests(unittest.TestCase):
    def test_scenarios_and_static_counts(self):
        self.assertEqual(len(cases()), 18)
        self.assertEqual(expected_launches(sample()), {'tmux': 5})
        self.assertEqual(expected_launches(dict(sample(), upstream=True, queue=True)), {'tmux': 5, 'queue': 1})
        self.assertEqual(expected_launches(sample(), 'watchInitial'), {'git': 235, 'tmux': 5})
        self.assertEqual(expected_launches(sample(), 'watchInitial', True), {'git': 1, 'tmux': 5})
        self.assertEqual(expected_launches(sample(), 'watchPolls'), {'git': 36, 'tmux': 5})
        self.assertEqual(expected_launches(sample(), 'watchPolls', True), {'tmux': 5})
        self.assertEqual(expected_launches(dict(sample(), registered=4), 'watchInitial'), {'git': 37, 'tmux': 5})

    def test_missing_sharing_probes_and_phantom_joins_are_gaps(self):
        batch = sample(2)
        del batch['reads'][0]['sharedGit']
        batch['reads'][1]['sharedGit'] = True
        case = report([batch], False)['cases'][PRIMARY]
        self.assertEqual(case['issues'], {'invalidSharingTrace': 2})
        self.assertEqual(case['launches']['git']['median'], 0)

    def test_shared_watch_inspection_still_needs_one_real_reader(self):
        batch = sample(1)
        joined = dict(batch['warmup'], sharedGit=True)
        batch.update(watchers=3, watchInitial=[dict(joined, launches={'git': 1, 'tmux': 5})] * 3,
                     pollsByClient=[2, 2, 2], watchPolls=[joined] * 6,
                     watchCycles={'pollsPerSec': 3}, watchIdle={'elapsedMs': 2000})
        case = report([batch], False)['cases']['3-70-3']
        self.assertEqual(case['issues'], {'missingGitOwner': 2})
        batch['watchInitial'][0] = dict(joined, sharedGit=False, launches={'git': 235, 'tmux': 5})
        for i in [0, 3]:
            batch['watchPolls'][i] = dict(joined, sharedGit=False, launches={'git': 36, 'tmux': 5})
        case = report([batch], False)['cases']['3-70-3']
        self.assertFalse(case['issues'])
        self.assertEqual(case['watchPolls']['joinedGitReads'], 4)

    def test_sensitivity_controls_cannot_hide_other_cases(self):
        for batch in (dict(sample(), watchers=1, queue=True), dict(sample(), queue=True, upstream=True)):
            with self.assertRaises(ValueError):
                report([batch], False)

    def test_rejects_unexpected_lifecycle_metadata(self):
        with self.assertRaisesRegex(ValueError, 'Unexpected lifecycle field'):
            report([dict(surfaces=3, pid=1234567)], False)

    def test_primary_nearest_rank_and_warmup_exclusion(self):
        batches = [sample() for _ in range(4)]
        for index, batch in enumerate(batches):
            for row in batch['reads']:
                row['roundTripMs'] += index * 5
        result = report(batches, True)
        self.assertEqual(result['cases'][PRIMARY]['roundTripMs'],
                         {'n': 20, 'min': 1, 'median': 10.5, 'p95': 19, 'max': 20})
        self.assertNotIn(f'{PRIMARY} has only 20 reads', result['gaps'])
        self.assertIn('3-70-1 has only 0 reads', result['gaps'])
        self.assertIn(f'{PRIMARY} has only 15 reads', report(batches[:3], True)['gaps'])

    def test_incomplete_or_degraded_run_fails(self):
        batch = sample()
        batch['reads'][0]['launches'] = {'git': 693, 'tmux': 5}
        batch['reads'][1]['ms'] = 2
        batch.update(cleanup=False, failure='TimeoutExpired', attempted=6, errors=1)
        result = report([batch], False)
        self.assertTrue(result['gaps'])
        case = result['cases'][PRIMARY]
        self.assertEqual(case['errors'], 1)
        self.assertEqual(case['issues'], {'launchCounts': 1, 'phaseAccounting': 1, 'cleanup': 1, 'incomplete': 1})

    def test_git_output_deadlines_are_not_silently_accepted(self):
        batch = sample(2)
        batch['reads'][0].update(launches={'git': 725, 'tmux': 5},
                                 gitOutcomes={'unavailable': 1, 'emptyHead': 1})
        batch['reads'][1]['gitOutcomes'] = {'outputOrExitDeadline': 2}
        data = report([batch], False)
        self.assertTrue(data['gaps'])
        self.assertEqual(data['cases'][PRIMARY]['issues'], {'launchCounts': 1, 'gitInspection': 2})
        self.assertEqual(data['cases'][PRIMARY]['gitOutcomes'],
                         {'unavailable': 1, 'emptyHead': 1, 'outputOrExitDeadline': 2})

    def test_missing_probe_or_checkout_verification_is_a_gap(self):
        batch = sample(1)
        del batch['headsVerified'], batch['reads'][0]['gitOutcomes']
        case = report([batch], False)['cases'][PRIMARY]
        self.assertEqual(case['issues'], {'missingGitTrace': 1, 'verifyHeads': 1})

    def test_missing_drain_is_not_counted_as_no_overlap(self):
        batch = sample(1)
        batch.update(cleanup=False, failure='Unclean server shutdown')
        del batch['reads'][0]['overlappingWatchers']
        result = report([batch], False)
        self.assertTrue(result['gaps'])
        self.assertEqual(result['cases'][PRIMARY]['issues']['incompleteDrain'], 1)
        self.assertEqual(result['cases'][PRIMARY]['overlappingWatchers'], {})

    def test_server_launch_failure_without_quit_time(self):
        batch = sample(0)
        batch.update(requested=5, cleanup=False, quitMs=None, failure='FileNotFoundError')
        del batch['warmup'], batch['attribution']
        result = report([batch], False)
        self.assertTrue(result['gaps'])
        self.assertIsNone(result['cases'][PRIMARY]['quitMs'])
        self.assertEqual(result['cases'][PRIMARY]['failures'], {'FileNotFoundError': 1})

    def test_rejects_mixed_builds(self):
        with self.assertRaises(ValueError):
            report([sample(), dict(sample(), build={'revision': 'two'})], False)

    def test_whole_idle_polls_and_actual_overlap(self):
        experiment = Experiment(None)
        experiment.intervals = [(15, 20)]
        experiment.watch_log = [
            {'kind': 'watchPoll', 'stream': client, 'startNs': start, 'stopNs': stop}
            for client, start, stop in [('a', 8, 12), ('a', 14, 17), ('b', 15, 18), ('b', 19, 21), ('c', 20, 23)]
        ]
        data = {'reads': [{}]}
        experiment.add_overlap(data)
        self.assertEqual(data['reads'][0]['overlappingWatchers'], 2)
        polls = completed_polls(experiment.watch_log, 10, 20)
        self.assertEqual([p['stream'] for p in polls], ['a', 'b'])

    def test_watch_rates_use_complete_cycles_per_stream(self):
        rows = [dict(stream=stream, startNs=start * 10**9, launches={'git': n, 'tmux': 1})
                for stream, start, n in [('a', 1, 7), ('b', 1, 5), ('a', 3, 9), ('b', 4, 17)]]
        self.assertEqual(cycle_rates(rows), {'pollsPerSec': 0.833, 'launchesPerSec': 6.0})
        with self.assertRaises(RuntimeError):
            cycle_rates(rows[:-1])

    def test_clock_units(self):
        before = dict(timeNs=0, serverUs=2000, childrenUs=3000)
        after = dict(timeNs=10**9, serverUs=502000, childrenUs=2003000, rss=2**20)
        self.assertEqual(cpu_delta(before, after),
                         {'elapsedMs': 1000, 'hostCPU': 50, 'childCPU': 200, 'hostRSSMiB': 1})

    def test_attribution_and_anonymization(self):
        fixture = Fixture(Path('/tmp/dy-r80-synthetic'), 1, 2, '', False)
        key = fixture.ids[0]
        fixture.panes[key] = 1234567
        fixture.listener = 43210
        resource = dict(sampleIntervalMs=100, cpuScale='single_core_100', processCount=1,
                        processes=[dict(pid=1234567, category='server', isUsefulWork=True)],
                        activeServices=[dict(pid=1234567, port=43210, source='libproc')],
                        listeningPorts=[43210], isPartialEstimate=False)
        data = dict(sampleIntervalMs=100, cpuScale='single_core_100',
                    entries=[dict(targetKind='workstream', targetId=key, resources=resource)])
        encoded = json.dumps(fixture.validate(data))
        for value in (key, '1234567', '43210', str(fixture.root)):
            self.assertNotIn(value, encoded)
        resource['listeningPorts'] = []
        with self.assertRaisesRegex(RuntimeError, 'port'):
            fixture.validate(data)

    def test_detects_probe_drift(self):
        with self.assertRaisesRegex(ValueError, 'profiling point'):
            instrument('CLI/TmuxInspector.swift', 'missing anchor')


if __name__ == '__main__':
    unittest.main()
