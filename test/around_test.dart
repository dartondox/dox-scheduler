import 'dart:async';

import 'package:dox_cache/dox_cache.dart' show CacheStore, MemoryDriver;
import 'package:dox_scheduler/dox_scheduler.dart';
import 'package:test/test.dart';

import 'fake_clock.dart';

void main() {
  DateTime tick = DateTime.utc(2026, 1, 1, 2);
  tearDown(() => Scheduler.around = null);

  Scheduler make(Schedule s) => Scheduler(
    tasks: s.tasks,
    store: CacheStore(MemoryDriver()),
    clock: FakeClock(tick),
    out: StringBuffer(),
    err: StringBuffer(),
  );

  test('around wraps each run, in its zone, and sees the outcome', () async {
    List<String> seen = <String>[];
    Schedule s = Schedule();
    s.call('ok', () => seen.add('work ${Zone.current[#run]}'));
    s.call('bad', () => throw StateError('boom'));
    Scheduler scheduler = make(s);
    Scheduler.around = (ScheduledTask task, TaskRun run) async {
      TaskOutcome outcome = await runZoned(
        run,
        zoneValues: <Object, Object>{#run: task.name},
      );
      seen.add('${task.name} ${outcome.name}');
      return outcome;
    };
    expect(await scheduler.runTask(scheduler.tasks[0], tick), TaskOutcome.ran);
    expect(
      await scheduler.runTask(scheduler.tasks[1], tick),
      TaskOutcome.failed,
    );
    expect(seen, <String>['work ok', 'ok ran', 'bad failed']);
  });

  test('a throwing around does not stop the task', () async {
    List<String> seen = <String>[];
    Schedule s = Schedule();
    s.call('a', () => seen.add('a'));
    s.call('b', () => seen.add('b'));
    Scheduler scheduler = make(s);
    Scheduler.around = (ScheduledTask task, TaskRun run) async {
      if (task.name == 'a') throw StateError('before');
      await run();
      throw StateError('after');
    };
    expect(await scheduler.runTask(scheduler.tasks[0], tick), TaskOutcome.ran);
    expect(await scheduler.runTask(scheduler.tasks[1], tick), TaskOutcome.ran);
    expect(seen, <String>['a', 'b']);
  });

  test('idle() waits for a run that around did not wait for', () async {
    List<String> seen = <String>[];
    Schedule s = Schedule();
    s.call('slow', () async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      seen.add('done');
    });
    Scheduler scheduler = make(s);
    Scheduler.around = (ScheduledTask task, TaskRun run) async {
      run().ignore();
      return TaskOutcome.ran;
    };
    await scheduler.runTask(scheduler.tasks.single, tick);
    expect(seen, isEmpty);
    await scheduler.idle();
    expect(seen, <String>['done']);
  });

  test('no around: the task runs as before', () async {
    Schedule s = Schedule();
    s.call('ok', () {});
    Scheduler scheduler = make(s);
    expect(await scheduler.runTask(scheduler.tasks[0], tick), TaskOutcome.ran);
  });
}
