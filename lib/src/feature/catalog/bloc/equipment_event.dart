import '../model/equipment.dart';

sealed class EquipmentEvent {
  const EquipmentEvent();
}

final class EquipmentRequested extends EquipmentEvent {
  const EquipmentRequested();
}

final class EquipmentConditionChanged extends EquipmentEvent {
  const EquipmentConditionChanged(this.condition);
  final EquipmentStatus condition;
}
