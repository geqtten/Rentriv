import '../model/equipment.dart';

sealed class EquipmentState {
  const EquipmentState(this.equipment);
  final Equipment? equipment;
}

final class EquipmentLoading extends EquipmentState {
  const EquipmentLoading([super.equipment]);
}

final class EquipmentReady extends EquipmentState {
  const EquipmentReady(Equipment super.equipment);
}

final class EquipmentFailure extends EquipmentState {
  const EquipmentFailure(this.error, [super.equipment]);
  final Object error;
}
