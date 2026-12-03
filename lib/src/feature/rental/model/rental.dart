import '../../../core/data/json.dart';
import '../../inspection/model/inspection.dart';

enum RentalStatus {
  draft,
  active,
  partial,
  closed,
  cancelled;

  bool get hasIssuedItems => this == active || this == partial;
}

enum RentalItemStatus {
  issueDraft('issue_draft'),
  issued('issued'),
  returnDraft('return_draft'),
  orderReturnDraft('order_return_draft'),
  returned('returned'),
  cancelled('cancelled');

  const RentalItemStatus(this.wireName);
  final String wireName;
  bool get needsReturn => this == issued || this == returnDraft;
}

final class Rental {
  Rental.fromJson(Json json)
    : id = json['id'] as String,
      contract = json['external_ref'] as String,
      customer = json['customer_ref'] as String,
      locationName = json['location_name'] as String,
      status = RentalStatus.values.byName(json['status'] as String),
      due = json['expected_return_at'] as String?,
      isOrderReturn = json['kind'] == 'order_return',
      items = List.unmodifiable(rows(json['items']).map(RentalItem.fromJson));

  final String id, contract, customer, locationName;
  final String? due;
  final RentalStatus status;
  final bool isOrderReturn;
  final List<RentalItem> items;

  bool get hasDraft =>
      status == RentalStatus.draft ||
      items.any((item) => item.status == RentalItemStatus.returnDraft);

  bool matches(String search) => [
    contract,
    customer,
    ...items.expand((item) => [item.name, item.inventoryNumber]),
  ].any((value) => value.toLowerCase().contains(search));
}

final class RentalItem {
  RentalItem.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      inventoryNumber = json['inventory_no'] as String,
      issueId = json['issue_id'] as String?,
      returnId = json['return_id'] as String?,
      quantity = json['quantity'] as int? ?? 1,
      status = RentalItemStatus.values.firstWhere(
        (status) => status.wireName == json['status'],
      );

  final String id, name, inventoryNumber;
  final String? issueId, returnId;
  final RentalItemStatus status;
  final int quantity;

  String? inspectionId(InspectionKind kind) => kind == InspectionKind.issue ? issueId : returnId;
}

final class RentalRequest {
  RentalRequest({
    required Iterable<String> equipmentIds,
    required this.contract,
    required this.customer,
    this.due,
  }) : equipmentIds = List.unmodifiable(equipmentIds);

  final List<String> equipmentIds;
  final String contract, customer;
  final DateTime? due;
}

typedef OrderReturnRequest = ({String reference, String equipmentId, int quantity});

final class RentalOperation {
  RentalOperation.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      customer = json['customer_ref'] as String,
      contract = json['external_ref'] as String,
      date = json['confirmed_at'] as String?,
      kind = InspectionKind.fromValue(json['kind']);

  final String id, name, customer, contract;
  final String? date;
  final InspectionKind kind;
}
