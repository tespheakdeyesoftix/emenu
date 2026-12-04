import 'dart:convert';
import 'dart:typed_data';

import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../register/register_controller.dart';
import '../sales/sale/customer/customer_directory.dart';

class CustomerService extends GetxService {
  CustomerService(this.register, {this.directCloud = false});

  final RegisterController register;
  final bool directCloud;
  final _photos = <String, Future<Uint8List?>>{};

  CustomerDirectory get directory =>
      CustomerDirectory(jsonRows(register.snapshot.value?['customers']));

  bool get canWrite => writeBlocker == null;

  String? get writeBlocker {
    final context = register.snapshot.value?['context'] as Map?;
    if (!directCloud && !register.online.value)
      return 'customer_create_offline';
    if (context?['read_only'] == true) return 'READ_ONLY';
    if ((context?['capabilities'] as Map?)?['customer_directory'] != true ||
        (!directCloud &&
            register.paired.value &&
            context?['store_customer_directory'] != true)) {
      return 'customer_create_unsupported';
    }
    return null;
  }

  bool canDelete(Json row) =>
      row['is_walk_in'] != true &&
      row['is_walk_in'] != 1 &&
      row['id'] != register.config['default_customer_id'];

  Future<void> refresh() {
    _photos.clear();
    return register.refreshRegister();
  }

  Future<Uint8List?>? photo(String id) {
    final cached = _photos[id];
    if (cached != null || !register.online.value) return cached;
    if (_photos.length >= 40) _photos.remove(_photos.keys.first);
    return _photos[id] = _loadPhoto(id);
  }

  Future<Uint8List?> _loadPhoto(String id) async {
    try {
      final result = await _request({'operation': 'photo', 'customer_id': id});
      final image = result['image'];
      return image is String ? base64Decode(image) : null;
    } on PosApiError {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<List<Json>> groups() async =>
      jsonRows((await _request({'operation': 'groups'}))['customer_groups']);

  Future<Json> save(String? id, Json fields, String commandId) {
    if (fields.containsKey('allow_credit') &&
        (register.context['capabilities'] as Map?)?['customer_credit'] !=
            true) {
      throw const FormatException('CUSTOMER_CREDIT_UPGRADE');
    }
    if (fields.containsKey('photo_upload') &&
        (register.context['capabilities'] as Map?)?['customer_photo_upload'] !=
            true) {
      throw const FormatException('CUSTOMER_PHOTO_UPGRADE');
    }
    if (fields.containsKey('photo_upload') || fields.containsKey('photo')) {
      _photos.remove(id);
    }
    return _request({
      'operation': id == null ? 'create' : 'update',
      'customer_id': ?id,
      'command_id': commandId,
      'fields': fields,
    });
  }

  Future<void> delete(String id, String commandId) async {
    await _request({
      'operation': 'delete',
      'customer_id': id,
      'command_id': commandId,
    });
    _photos.remove(id);
  }

  Future<Json> _request(Json input) => directCloud
      ? register.requestCloudCustomers(input)
      : register.requestCustomers(input);
}
