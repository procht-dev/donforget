/// Pure, deterministic condition and interval evaluation engine for donforget.
library rule_engine;

export 'src/evaluators/rule_evaluator.dart';
export 'src/formatting/rule_formatter.dart';
export 'src/models/completion_stats.dart';
export 'src/models/evaluation_inputs.dart';
export 'src/models/evaluation_result.dart';
export 'src/models/starter_templates.dart';
export 'src/models/trigger_rule.dart';
export 'src/scheduling/hysteresis_policy.dart';
export 'src/scheduling/quiet_hours_adjuster.dart';
export 'src/time/calendar_date.dart';
export 'src/time/clock.dart';
