import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'amule_dtos.dart';

part 'amule_api_client.g.dart';

/// REST client for `amuleapi` (`/api/v1/`), written by hand: amuleapi
/// publishes no OpenAPI spec to generate it from.
@RestApi()
abstract class AmuleApiClient {
  factory AmuleApiClient(Dio dio, {String? baseUrl}) = _AmuleApiClient;

  @GET('/api/v1/health')
  Future<HealthResponseDto> getHealth();

  @GET('/api/v1/status')
  Future<StatusResponseDto> getStatus();

  @POST('/api/v1/search')
  Future<SearchEntryDto> startSearch(@Body() StartSearchRequestDto body);

  @GET('/api/v1/search/{id}/results')
  Future<SearchResultsResponseDto> getSearchResults(
    @Path('id') int id, {
    @Query('limit') required int limit,
    @Query('sort') required String sort,
    @Query('order') required String order,
  });

  @DELETE('/api/v1/search/{id}')
  Future<void> deleteSearch(@Path('id') int id);

  @POST('/api/v1/search/results/{hash}/download')
  Future<void> downloadSearchResult(
    @Path('hash') String hash,
    @Body() Map<String, dynamic> body,
  );

  @GET('/api/v1/downloads')
  Future<DownloadsResponseDto> getDownloads(
    @Query('status') String status, {
    @Query('limit') required int limit,
  });

  @GET('/api/v1/shared')
  Future<SharedFilesResponseDto> getShared({
    @Query('limit') required int limit,
  });

  @GET('/api/v1/shared/{hash}')
  Future<SharedFileDetailDto> getSharedFile(@Path('hash') String hash);

  @DELETE('/api/v1/shared/{hash}')
  Future<void> deleteSharedFile(
    @Path('hash') String hash,
    @Body() DeleteSharedFileRequestDto body,
  );

  @GET('/api/v1/downloads/{hash}')
  Future<DownloadDetailDto> getDownload(@Path('hash') String hash);

  @PATCH('/api/v1/downloads/{hash}')
  Future<DownloadItemDto> updateDownload(
    @Path('hash') String hash,
    @Body() DownloadActionRequestDto body,
  );

  @DELETE('/api/v1/downloads/{hash}')
  Future<void> deleteDownload(
    @Path('hash') String hash,
    @Body() Map<String, dynamic> body,
  );

  @POST('/api/v1/downloads_clear_completed')
  Future<BulkResultsResponseDto> clearCompletedDownloads(
    @Body() Map<String, dynamic> body,
  );

  @POST('/api/v1/downloads')
  Future<BulkResultsResponseDto> addDownloadLinks(
    @Body() AddDownloadLinksRequestDto body,
  );

  @POST('/api/v1/networks/connect')
  Future<void> connectNetworks(@Body() NetworkConnectRequestDto body);

  @GET('/api/v1/preferences')
  Future<PreferencesResponseDto> getPreferences();

  @PATCH('/api/v1/preferences')
  Future<PreferencesResponseDto> updatePreferences(
    @Body() UpdatePreferencesRequestDto body,
  );

  @GET('/api/v1/servers')
  Future<ServersResponseDto> getServers({@Query('limit') required int limit});

  @POST('/api/v1/servers')
  Future<void> addServer(@Body() AddServerRequestDto body);

  @POST('/api/v1/servers/{ecid}/connect')
  Future<void> connectToServer(@Path('ecid') int ecid);

  @DELETE('/api/v1/servers/{ecid}')
  Future<void> deleteServer(@Path('ecid') int ecid);

  @PATCH('/api/v1/servers/{ecid}')
  Future<ServerDto> updateServer(
    @Path('ecid') int ecid,
    @Body() UpdateServerRequestDto body,
  );

  @POST('/api/v1/servers_update')
  Future<void> updateServerList(@Body() UpdateFromUrlRequestDto body);

  @POST('/api/v1/kad/bootstrap')
  Future<void> bootstrapKad(@Body() KadBootstrapRequestDto body);

  @POST('/api/v1/kad/update')
  Future<void> updateKadNodes(@Body() UpdateFromUrlRequestDto body);
}
