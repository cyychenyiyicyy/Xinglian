import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/common/widgets/route_aware_mixin.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class XinglianFeed extends StatefulWidget {
  const XinglianFeed({super.key});

  @override
  State<XinglianFeed> createState() => _FeedState();
}

class _FeedState extends State<XinglianFeed>
    with RouteAware, RouteAwareMixin, WidgetsBindingObserver {
  final items = <HotVideoItemModel>[];
  final seen = <String>{};
  int page = 1, selected = 0;
  bool fetching = false, end = false, visible = true, foreground = true;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  Future<void> load() async {
    if (fetching || end) return;
    setState(() { fetching = true; error = null; });
    try {
      final batch = (await VideoHttp.hotVideoList(pn: page, ps: 20)).data;
      if (!mounted) return;
      final fresh = batch.where((v) => v.cid != null && v.aid != null &&
          v.bvid != null && seen.add(v.bvid!)).toList();
      items.addAll(fresh);
      end = fresh.isEmpty;
      page++;
    } catch (e) {
      error = '加载失败 · $e';
    } finally {
      if (mounted) setState(() => fetching = false);
    }
  }

  @override
  void didPushNext() => setState(() => visible = false);
  @override
  void didPopNext() => setState(() => visible = true);
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      setState(() => foreground = state == AppLifecycleState.resumed);
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return Scaffold(backgroundColor: const Color(0xff10111b),
      body: SafeArea(child: Column(children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(children: [
            IconButton(tooltip: '浏览首页', color: Colors.white,
              onPressed: () => Get.back(), icon: const Icon(Icons.grid_view_rounded)),
            const SizedBox(width: 8),
            const Text('星涟', style: TextStyle(color: Colors.white, fontSize: 22,
                fontWeight: FontWeight.w700, letterSpacing: 2)),
            const SizedBox(width: 12),
            const Text('热门', style: TextStyle(color: Color(0xff97e5df))),
            const Spacer(),
            IconButton(tooltip: '搜索', color: Colors.white, onPressed: () => Get.toNamed('/search'),
                icon: const Icon(Icons.search)),
          ])),
        Expanded(child: items.isEmpty
            ? Center(child: fetching ? const CircularProgressIndicator() :
                FilledButton.tonal(onPressed: () { end = false; load(); },
                  child: Text(error ?? '暂无视频，重新加载')))
            : PageView.builder(scrollDirection: Axis.vertical,
                itemCount: items.length + 1, onPageChanged: (i) {
                  setState(() => selected = i);
                  if (i >= items.length - 3) load();
                }, itemBuilder: (context, i) {
                  if (i == items.length) {
                    return Center(child: fetching ? const CircularProgressIndicator() :
                        TextButton(onPressed: end ? () => Get.back() : load,
                            child: Text(end ? '已看完 · 回到首页' : '重新加载')));
                  }
                  final item = items[i];
                  return _Clip(key: ValueKey(item.bvid), item: item, wide: wide,
                      active: i == selected && visible && foreground);
                })),
      ])));
  }
}

class _Clip extends StatefulWidget {
  const _Clip({super.key, required this.item, required this.active, required this.wide});
  final HotVideoItemModel item;
  final bool active, wide;

  @override
  State<_Clip> createState() => _ClipState();
}

class _ClipState extends State<_Clip> {
  bool liked = false, favorite = false, busy = false;
  int generation = 0;
  HotVideoItemModel get item => widget.item;

  @override
  void initState() { super.initState(); if (widget.active) relation(); }
  @override
  void didUpdateWidget(_Clip old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) relation();
  }

  Future<void> relation() async {
    final id = ++generation;
    if (!Accounts.main.isLogin) { liked = favorite = false; return; }
    try {
      final r = (await VideoHttp.videoRelation(bvid: item.bvid!)).data;
      if (mounted && id == generation) {
        setState(() { liked = r.like == true; favorite = r.favorite == true; });
      }
    } catch (_) { /* Interactive actions report request errors. */ }
  }

  Future<void> interact(bool save) async {
    if (busy) return;
    if (!Accounts.main.isLogin) { await Get.toNamed('/loginPage'); return; }
    busy = true;
    generation++;
    try {
      if (save) {
        final folders = (await FavHttp.videoInFolder(mid: Accounts.main.mid,
            rid: item.aid!, type: 2)).data.list;
        if (!mounted || !widget.active) return;
        if (folders == null || folders.isEmpty) throw StateError('暂无可用收藏夹');
        final folder = await showModalBottomSheet<int>(context: context, useSafeArea: true,
          showDragHandle: true, builder: (ctx) => ListView(shrinkWrap: true, children: [
            const ListTile(title: Text('选择收藏夹')),
            for (final folder in folders) ListTile(title: Text(folder.title),
              leading: Icon(folder.favState == 1 ? Icons.bookmark : Icons.bookmark_border),
              onTap: () => Navigator.pop(ctx, folder.id)),
          ]));
        if (folder == null || !mounted) return;
        final remove = folders.firstWhere((f) => f.id == folder).favState == 1;
        final result = await FavHttp.favVideo(resources: '${item.aid}:2',
            addIds: remove ? '' : '$folder', delIds: remove ? '$folder' : '');
        if (!result.isSuccess) throw StateError(result.toString());
        await relation();
      } else {
        final previous = (await VideoHttp.videoRelation(bvid: item.bvid!)).data.like == true;
        final result = await VideoHttp.likeVideo(bvid: item.bvid!, type: !previous);
        if (!result.isSuccess) throw StateError(result.toString());
        if (mounted) setState(() => liked = !previous);
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally { busy = false; }
  }

  void detail([bool comments = false]) {
    PageUtils.toVideoPage(aid: item.aid, bvid: item.bvid, cid: item.cid!,
        title: item.title, cover: item.cover, dimension: item.dimension,
        extraArguments: {'openComments': comments});
  }

  @override
  Widget build(BuildContext context) {
    final info = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('@${item.owner.name ?? "UP主"}', maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xff97e5df), fontSize: 15, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(item.title, maxLines: widget.wide ? 5 : 3, overflow: TextOverflow.ellipsis,
          style: TextStyle(color: Colors.white, fontSize: widget.wide ? 24 : 19,
            height: 1.35, fontWeight: FontWeight.w600)),
      ]);
    final actions = Wrap(children: [
      IconButton(tooltip: liked ? '取消赞' : '点赞', onPressed: () => interact(false),
          color: liked ? const Color(0xffff92b8) : Colors.white,
          icon: Icon(liked ? Icons.favorite : Icons.favorite_border)),
      IconButton(tooltip: '评论', color: Colors.white, onPressed: () => detail(true),
          icon: const Icon(Icons.chat_bubble_outline)),
      IconButton(tooltip: '收藏夹', color: favorite ? const Color(0xffffdc8a) : Colors.white,
          onPressed: () => interact(true), icon: Icon(favorite ? Icons.bookmark : Icons.bookmark_border)),
      IconButton(tooltip: '视频详情', color: Colors.white, onPressed: detail,
          icon: const Icon(Icons.more_horiz)),
    ]);
    final picture = Stack(fit: StackFit.expand, children: [
      if (item.cover != null) Image.network(item.cover!.replaceFirst('http:', 'https:'),
        fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox.shrink()),
      if (widget.active) _Playback(item: item),
    ]);
    if (widget.wide) {
      return Row(children: [Expanded(child: picture), SizedBox(width: 292,
        child: Padding(padding: const EdgeInsets.all(24), child: Column(
          mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start,
          children: [info, const SizedBox(height: 20), actions])) )]);
    }
    return Stack(fit: StackFit.expand, children: [picture,
      Align(alignment: Alignment.bottomCenter, child: Container(width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 34, 18, 10),
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter,
            end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xe610111b)])),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
          children: [info, actions]))),
    ]);
  }
}

class _Playback extends StatefulWidget {
  const _Playback({required this.item});
  final HotVideoItemModel item;
  @override
  State<_Playback> createState() => _PlaybackState();
}

class _PlaybackState extends State<_Playback> {
  Player? player;
  VideoController? controller;
  String? failure;
  StreamSubscription<String>? errors;

  @override
  void initState() { super.initState(); start(); }
  Future<void> start() async {
    try {
      final item = widget.item;
      final data = (await VideoHttp.videoUrl(bvid: item.bvid, cid: item.cid!,
          qn: 64, tryLook: false, videoType: .ugc)).data;
      if (!mounted) return;
      final videos = data.dash?.video;
      String url;
      if (videos != null && videos.isNotEmpty) {
        final v = videos.firstWhere((v) => v.id <= 64 && v.codecid == 7, orElse: () => videos.last);
        url = VideoUtils.getCdnUrl(v.playUrls);
        final audio = data.dash?.audio?.firstOrNull;
        if (audio != null) {
          final a = VideoUtils.getCdnUrl(audio.playUrls, isAudio: true);
          url = 'edl://!no_chapters;%${utf8.encode(url).length}%$url;!new_stream;!no_chapters;%${utf8.encode(a).length}%$a';
        }
      } else {
        url = data.durl!.first.url!;
      }
      final p = await Player.create();
      if (!mounted) { await p.dispose(); return; }
      player = p;
      final c = await VideoController.create(p);
      if (!mounted) return;
      p.setMediaHeader(userAgent: BrowserUa.pc, referer: 'https://www.bilibili.com/');
      errors = p.stream.error.listen((s) {
        if (mounted && s.isNotEmpty) setState(() => failure = s);
      });
      await p.open(Media(url));
      if (mounted) setState(() => controller = c);
    } catch (e) { if (mounted) setState(() => failure = '$e'); }
  }
  @override
  void dispose() { errors?.cancel(); player?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    if (failure != null) return Center(child: FilledButton.tonalIcon(
      onPressed: () async {
        setState(() { failure = null; controller = null; });
        await errors?.cancel();
        final previous = player;
        player = null;
        await previous?.dispose();
        if (mounted) await start();
      }, icon: const Icon(Icons.refresh), label: const Text('播放失败 · 重试')));
    if (controller == null) return const Center(child: CircularProgressIndicator());
    return GestureDetector(behavior: HitTestBehavior.opaque,
      onTap: () => player!.state.playing ? player!.pause() : player!.play(),
      child: Stack(fit: StackFit.expand, children: [
        ColoredBox(color: Colors.black, child: FittedBox(fit: BoxFit.contain,
          child: SimpleVideo(controller: controller!, fill: Colors.black))),
        StreamBuilder<bool>(stream: player!.stream.playing, initialData: player!.state.playing,
          builder: (_, snap) => snap.data == false
              ? const Center(child: Icon(Icons.play_circle_fill, size: 60, color: Colors.white70))
              : const SizedBox.shrink()),
      ]));
  }
}
