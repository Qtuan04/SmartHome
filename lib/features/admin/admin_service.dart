part of 'admin_console.dart';

extension _OperationsTools on _AdminConsoleState {
  Future<_Json> _serviceRequest(_Json request) async {
    final repo = _repo;
    if (repo is AdminServiceRepository) {
      return (repo as AdminServiceRepository).service(request);
    }
    throw const PostgrestException(
      message: 'Cần cập nhật API quản trị.',
      code: '22023',
    );
  }
}
