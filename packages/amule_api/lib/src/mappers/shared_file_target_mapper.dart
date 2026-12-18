import '../api/amule_dtos.dart';
import '../models/shared_file_target.dart';

/// The file about to be deleted, as the engine describes it.
SharedFileTarget sharedFileTargetFromDto(SharedFileDetailDto dto) =>
    SharedFileTarget(
      ecid: dto.ecid,
      name: dto.name,
      directory: dto.directory,
      incomplete: dto.incomplete,
    );

/// The confirmation body: the same four fields, uninterpreted.
DeleteSharedFileRequestDto deleteRequestFromTarget(SharedFileTarget target) =>
    DeleteSharedFileRequestDto(
      confirmedTarget: SharedFileDetailDto(
        ecid: target.ecid,
        name: target.name,
        directory: target.directory,
        incomplete: target.incomplete,
      ),
    );
