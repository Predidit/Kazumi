import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/modules/bangumi/bangumi_interest.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/bangumi/bangumi_relation.dart';
import 'package:kazumi/modules/bangumi/bangumi_review.dart';
import 'package:kazumi/modules/collect/collect_module.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/request/apis/bangumi_api.dart';
import 'package:mobx/mobx.dart';
import 'package:kazumi/utils/async_session.dart';
import 'package:kazumi/services/storage/bangumi_interest_store.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/modules/comments/comment_item.dart';
import 'package:kazumi/modules/characters/character_item.dart';
import 'package:kazumi/modules/staff/staff_item.dart';

part 'info_controller.g.dart';

class InfoController = _InfoController with _$InfoController;

abstract class _InfoController with Store {
  _InfoController(this.collectController);

  final CollectController collectController;
  bool get reviewsEnabled => BangumiInterestStore.instance.enabled;
  Future<bool> Function(BangumiReview) reviewSubmitter(int localType) {
    final session = BangumiInterestStore.instance.session;
    return (review) async =>
        session.isActive && await rateBangumi(review, localType: localType);
  }

  late BangumiItem bangumiItem;

  @observable
  bool isLoading = false;

  @observable
  var pluginSearchResponseList = ObservableList<PluginSearchResponse>();

  @observable
  var pluginSearchStatus = ObservableMap<String, PluginSearchStatus>();

  @observable
  var commentsList = ObservableList<CommentItem>();

  @observable
  var characterList = ObservableList<CharacterItem>();

  @observable
  var staffList = ObservableList<StaffFullItem>();

  @observable
  var relationList = ObservableList<BangumiRelation>();

  @observable
  bool relationsIsLoading = false;

  @observable
  bool relationsQueryTimeout = false;

  @observable
  bool relationsHasLoaded = false;

  int _relationRequestGeneration = 0;

  bool _isFillingInterestUserProfile = false;
  User? _interestUser;
  AsyncSession? _profileSession;

  BangumiInterest? get interest => BangumiInterestStore.instance
      .get(bangumiItem.id)
      ?.copyWithUser(
        user: (_profileSession?.isActive ?? false)
            ? _interestUser
            : null,
      );

  int _commentsOffset = 0;

  void clearComments() {
    commentsList.clear();
    _commentsOffset = 0;
  }

  Future<bool> fillInterestUserProfileIfNeeded() async {
    final interest = this.interest;
    if (interest == null || interest.hasUserProfile) {
      return false;
    }
    if (_isFillingInterestUserProfile) {
      return false;
    }
    _isFillingInterestUserProfile = true;
    final session = BangumiInterestStore.instance.session;
    try {
      final user = await BangumiApi.getCurrentUser();
      if (user == null || !session.isActive) {
        return false;
      }
      _interestUser = user;
      _profileSession = session;
      return true;
    } catch (e) {
      KazumiLogger()
          .e('InfoController: failed to fill interest user profile', error: e);
      return false;
    } finally {
      _isFillingInterestUserProfile = false;
    }
  }

  void _removeCurrentUserFromPublicComments() {
    final interest = this.interest;
    if (interest == null) return;
    final userId = interest.user?.id;
    if (userId == null) return;
    commentsList.removeWhere((item) => item.user.id == userId);
  }

  Future<void> queryBangumiInfoByID(int id, {String type = "init"}) async {
    isLoading = true;
    try {
      await _updateBangumiInfoByID(id, type: type);
    } finally {
      isLoading = false;
    }
  }

  Future<bool> refreshBangumiInfoByID(int id) {
    return _updateBangumiInfoByID(id, type: "update");
  }

  Future<BangumiInterest?> loadReview() async {
    final store = BangumiInterestStore.instance;
    final session = store.session;
    final id = bangumiItem.id;
    final write = store.begin(id);
    final value = await BangumiApi.getBangumiInfoByID(id, personal: true);
    if (value == null || !session.isActive || bangumiItem.id != id) {
      throw StateError(
        'Personal review unavailable or request no longer active',
      );
    }
    await write.commit({id: value.interest});
    return value.interest;
  }

  Future<bool> _updateBangumiInfoByID(int id, {required String type}) async {
    final interests = BangumiInterestStore.instance;
    final write = interests.begin(id);
    final personal = interests.enabled;
    final value = await BangumiApi.getBangumiInfoByID(id, personal: personal);
    if (value == null) return false;
    if (type == "init") {
      bangumiItem = value;
    } else {
      // alias 里可能存着用户自定义的检索关键词（source_sheet 会写入本地收藏），
      // 也可能已被用户手动删过某些别名；静默刷新若直接用服务端 alias 覆盖，会
      // 清掉自定义关键词并复活已删别名。因此本地已有别名时一律保留；但本地别名
      // 为空（如 Bangumi 导入的条目）时改用服务端别名，否则这类条目永远拿不到别名。
      // #2825 评审。
      final CollectedBangumi? localCollectible =
          collectController.getCollectible(id);
      final List<String> localAlias =
          localCollectible?.bangumiItem.alias ?? const <String>[];
      bangumiItem.name = value.name;
      bangumiItem.nameCn = value.nameCn;
      bangumiItem.summary = value.summary;
      bangumiItem.tags = value.tags;
      bangumiItem.rank = value.rank;
      bangumiItem.airDate = value.airDate;
      bangumiItem.airWeekday = value.airWeekday;
      bangumiItem.alias = localAlias.isNotEmpty ? localAlias : value.alias;
      bangumiItem.ratingScore = value.ratingScore;
      bangumiItem.votes = value.votes;
      bangumiItem.votesCount = value.votesCount;
    }
    if (personal) await write.commit({id: value.interest});
    await collectController.updateLocalCollect(bangumiItem, markRefreshed: true);
    return true;
  }

  Future<void> queryBangumiCommentsByID(int id, {bool refresh = true}) async {
    await _updateBangumiCommentsByID(
      id,
      refresh: refresh,
      clearBeforeFetch: true,
    );
  }

  Future<void> _updateBangumiCommentsByID(
    int id, {
    required bool refresh,
    required bool clearBeforeFetch,
  }) async {
    if (refresh) {
      if (clearBeforeFetch) {
        clearComments();
      }
    }
    final offset = refresh ? 0 : _commentsOffset;
    await BangumiApi.getBangumiCommentsByID(id, offset: offset).then((value) {
      if (refresh && !clearBeforeFetch) {
        commentsList = ObservableList<CommentItem>.of(value.commentList);
      } else {
        commentsList.addAll(value.commentList);
      }
      _commentsOffset = refresh
          ? value.commentList.length
          : _commentsOffset + value.commentList.length;
      _removeCurrentUserFromPublicComments();
    });
    KazumiLogger().i(
        'InfoController: loaded comments list length ${commentsList.length}, offset $_commentsOffset');
  }

  Future<void> refreshBangumiCommentsSilently(int id) async {
    if (commentsList.isEmpty) {
      return;
    }
    await _updateBangumiCommentsByID(
      id,
      refresh: true,
      clearBeforeFetch: false,
    );
  }

  Future<void> queryBangumiCharactersByID(int id) async {
    characterList.clear();
    await BangumiApi.getCharatersByBangumiID(id).then((value) {
      characterList.addAll(value.charactersList);
    });
    Map<String, int> relationValue = {
      '主角': 1,
      '配角': 2,
      '客串': 3,
    };

    try {
      characterList.sort((a, b) {
        int valueA = relationValue[a.relation] ?? 4;
        int valueB = relationValue[b.relation] ?? 4;
        return valueA.compareTo(valueB);
      });
    } catch (e) {
      KazumiDialog.showToast(message: '$e');
    }
    KazumiLogger().i(
        'InfoController: loaded character list length ${characterList.length}');
  }

  Future<void> queryBangumiStaffsByID(int id) async {
    staffList.clear();
    await BangumiApi.getBangumiStaffByID(id).then((value) {
      staffList.addAll(value.data);
    });
    KazumiLogger()
        .i('InfoController: loaded staff list length ${staffList.length}');
  }

  @action
  void clearRelations() {
    _relationRequestGeneration++;
    relationList = ObservableList<BangumiRelation>();
    relationsIsLoading = false;
    relationsQueryTimeout = false;
    relationsHasLoaded = false;
  }

  bool get canLoadRelations =>
      !relationsHasLoaded && !relationsIsLoading && !relationsQueryTimeout;

  @action
  Future<void> queryBangumiRelationsByID(int id) async {
    if (relationsIsLoading) return;

    final requestGeneration = ++_relationRequestGeneration;
    relationsIsLoading = true;
    relationsQueryTimeout = false;
    relationsHasLoaded = false;
    try {
      final relations = await resolveRelatedAnimeChain(
        currentSubjectId: id,
        fetchRelations: BangumiApi.getBangumiRelationsByID,
      );
      if (!_isCurrentRelationRequest(requestGeneration, id)) {
        return;
      }
      relationList = ObservableList<BangumiRelation>.of(relations);
      relationsHasLoaded = true;
      KazumiLogger().i(
        'InfoController: loaded related anime list length ${relationList.length}',
      );
    } catch (_) {
      if (_isCurrentRelationRequest(requestGeneration, id)) {
        relationsQueryTimeout = true;
        rethrow;
      }
    } finally {
      if (_isCurrentRelationRequest(requestGeneration, id)) {
        relationsIsLoading = false;
      }
    }
  }

  bool _isCurrentRelationRequest(int requestGeneration, int subjectId) =>
      requestGeneration == _relationRequestGeneration &&
      bangumiItem.id == subjectId;

  Future<bool> rateBangumi(
    BangumiReview review, {
    required int localType,
  }) async {
    final interests = BangumiInterestStore.instance;
    final session = interests.session;
    final subjectId = bangumiItem.id;
    final write = interests.begin(subjectId);
    final updated = await BangumiApi.addOrUpdateBangumiEvaluationBySubjectID(
      subjectId,
      localType,
      comment: review.comment,
      rate: review.score,
      tags: review.tags,
    );
    if (!updated) return false;
    if (!session.isActive || !interests.enabled) {
      return true;
    }

    final reviewInterest = BangumiInterest.mergeLocalSubmission(
      previous: interests.get(subjectId),
      rate: review.score,
      comment: review.comment,
      tags: review.tags,
    );
    await write.commit({subjectId: reviewInterest});
    if (bangumiItem.id != subjectId) return true;
    await fillInterestUserProfileIfNeeded();
    if (!session.isActive || bangumiItem.id != subjectId) return true;
    _removeCurrentUserFromPublicComments();
    await refreshBangumiCommentsSilently(bangumiItem.id);
    await refreshBangumiInfoByID(bangumiItem.id);
    return true;
  }
}
