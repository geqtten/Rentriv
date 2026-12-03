import 'dart:convert';
import 'dart:typed_data';

import 'package:rentriv/src/core/data/api.dart';
import 'package:rentriv/src/core/logic/composition_root.dart';
import 'package:rentriv/src/feature/inspection/bloc/inspection_bloc.dart';
import 'package:rentriv/src/feature/inspection/model/inspection.dart';
import 'package:rentriv/src/feature/session/model/session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/memory_session_data_source.dart';
import 'support/memory_store.dart';

void main() {
  test(
    'Restart restores fields and photos, then replays an upload with the same revision and key',
    () async {
      final store = MemoryStore();
      final credentials = MemorySessionDataSource()
        ..value = const Session(
          userId: 'user',
          organizationId: 'company',
          accessToken: 'access',
          refreshToken: 'refresh',
        );
      final snapshot = <String, dynamic>{
        'id': 'inspection',
        'item_id': 'rental-item',
        'revision': 1,
        'kind': 'issue',
        'status': 'draft',
        'equipment_name': 'Перфоратор',
        'angles': ['Общий вид'],
        'checklist_schema': ['Корпус цел'],
        'checklist': <String, String>{},
        'kit': {'Кейс': null},
        'notes': '',
        'condition': 'available',
        'photos': <dynamic>[],
      };
      var online = true;
      var disconnectAfterUpload = true;
      final photoKeys = <String>[];
      final photoRevisions = <int>[];
      var patchCalls = 0;
      var uploads = 0;

      final client = MockClient((request) async {
        if (!online) throw http.ClientException('Offline');
        final method = request.method;
        final body = request.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(request.body) as Map<String, dynamic>;
        if (request.url.path.endsWith('/photos')) {
          photoKeys.add(request.headers['Idempotency-Key']!);
          photoRevisions.add(body['revision'] as int);
          if (disconnectAfterUpload) {
            uploads++;
            snapshot['revision'] = 3;
            snapshot['photos'] = [
              {'angle': body['angle'], 'id': 'stored-photo'},
            ];
            disconnectAfterUpload = false;
            online = false;
            throw http.ClientException('Response lost after commit');
          }
          return http.Response('{"revision":3,"id":"stored-photo"}', 200);
        }
        if (method == 'PATCH') {
          patchCalls++;
          snapshot.addAll(body);
          snapshot['revision'] = 2;
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode(snapshot)),
          200,
          headers: {'Content-Type': 'application/json'},
        );
      });

      Future<InspectionBloc> open() async {
        final app = composeDependencies(
          api: Api('https://rentriv.test', client),
          localStore: store,
          sessionDataSource: credentials,
        );
        await app.session.restore();
        final bloc = InspectionBloc(repository: app.inspection, inspectionId: 'inspection');
        await bloc.execute(const InspectionRequested()).timeout(const Duration(seconds: 4));
        return bloc;
      }

      var bloc = await open();
      final edits = bloc.stream.firstWhere((state) => state.draft?.photos.isNotEmpty == true);
      bloc
        ..add(const InspectionNotesChanged('Сохранить без сети'))
        ..add(const InspectionAnswerChanged('Корпус цел', 'yes'))
        ..add(const InspectionKitChecked('Кейс', true))
        ..add(
          InspectionPhotoSelected(
            InspectionPhotoSelection(
              angle: 'Общий вид',
              bytes: Uint8List.fromList([22, 23]),
              source: PhotoSource.camera,
            ),
          ),
        );
      await edits.timeout(const Duration(seconds: 4));
      final dropped = await bloc
          .execute(const InspectionSyncRequested())
          .timeout(const Duration(seconds: 4));
      expect(dropped.offline, isTrue);
      expect(dropped.unsynced, isTrue);
      await bloc.close().timeout(const Duration(seconds: 4));

      bloc = await open();
      expect(bloc.state.offline, isTrue);
      expect(bloc.state.draft?.fields.notes, 'Сохранить без сети');
      expect(bloc.state.draft?.fields.checklist, {'Корпус цел': 'yes'});
      expect(bloc.state.draft?.photos['Общий вид']?.bytes, [22, 23]);
      online = true;
      final done = await bloc
          .execute(const InspectionSyncRequested())
          .timeout(const Duration(seconds: 4));
      expect(done.unsynced, isFalse);
      expect(done.record?.photos.single.id, 'stored-photo');
      expect(photoKeys.length, 2);
      expect(photoKeys.toSet().length, 1);
      expect(photoRevisions, [2, 2]);
      expect(patchCalls, 1);
      expect(uploads, 1);
      await bloc.close().timeout(const Duration(seconds: 4));
    },
  );
}
