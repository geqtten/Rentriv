import '../../../core/data/json.dart';

final class RentalAnalytics {
  RentalAnalytics.fromJson(Json json)
    : equipmentCount = json['equipment_count'] as int,
      completedReturns = json['completed_returns'] as int,
      lateReturns = json['late_returns'] as int,
      overdueItems = json['overdue_items'] as int,
      confirmedDefects = json['confirmed_defects'] as int,
      damagedReturns = json['damaged_returns'] as int,
      repairHours = (json['repair_hours'] as num).toDouble(),
      utilization = (json['utilization'] as num?)?.toDouble();

  final int equipmentCount,
      completedReturns,
      lateReturns,
      overdueItems,
      confirmedDefects,
      damagedReturns;
  final double repairHours;
  final double? utilization;

  double? get damageFrequency =>
      completedReturns == 0 ? null : 100 * damagedReturns / completedReturns;
}
