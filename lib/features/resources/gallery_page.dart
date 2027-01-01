import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/network/api_exception.dart';
import '../../core/plugins/plugin_manager.dart';
import '../../core/plugins/plugin_models.dart';
import '../../core/responsive/breakpoints.dart';
import '../../core/storage/image_cache_manager.dart';
import '../../core/util/formatters.dart';
import '../../core/util/urls.dart';
import '../../core/watermark/watermark_service.dart';
import '../../data/api/oss_api.dart';
import '../../data/api/picture_api.dart';
import '../../data/models/picture.dart';
import '../../shared/widgets/app_actions.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/fab_menu.dart';
import '../../shared/widgets/image_preview.dart';
import '../../shared/widgets/plugin_actions.dart';
import '../../shared/widgets/tb_progress.dart';
import 'picture_detail_page.dart';

/// 图库（网格 + 多选 + 大图查看）
class GalleryTab extends StatefulWidget {
  const GalleryTab({super.key, this.recycle = false});

  final bool recycle;

  @override
  State<GalleryTab> createState() => GalleryTabState();
}

class GalleryTabState extends State<GalleryTab>
    with AutomaticKeepAliveClientMixin {
  static const List<String> _imageExtensions = <String>[
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'bmp',
  ];

  final ScrollController _controller = ScrollController();

  final List<PictureItem> _items = <PictureItem>[];
  bool _loading = false;
  bool _loadingMore = false;
  bool _uploading = false;
  String? _error;
  bool _hasMore = true;

  /// 当前选中的图片 id。
  final Set<String> _selectedIds = <String>{};

  /// 移动端长按/点击后进入多选模式，复选框随多选模式出现。
  bool _selectionMode = false;

  /// 每个缩略图的 RenderBox 用来做桌面端框选命中判断。
  final Map<String, GlobalKey> _tileKeys = <String, GlobalKey>{};
  final GlobalKey _stackKey = GlobalKey();

  bool _marqueePointerDown = false;
  bool _marqueeDragging = false;
  bool _marqueeAdditive = false;
  Offset? _marqueeStart;
  Offset? _marqueeCurrent;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onScroll);
    reload();
  }

  @override
  void dispose() {
    _controller.removeListener(_onScroll);
    _controller.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_controller.position.pixels >=
        _controller.position.maxScrollExtent - 240) {
      _loadMore();
    }
  }

  Future<void> reload() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await PictureApi.getPictures(
        recycle: widget.recycle,
        skip: 0,
      );
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _hasMore = _items.length < page.total && page.items.isNotEmpty;
        _loading = false;
        final ids = _items.map((item) => item.id).toSet();
        _selectedIds.removeWhere((id) => !ids.contains(id));
        _tileKeys.removeWhere((id, _) => !ids.contains(id));
        if (_selectedIds.isEmpty) _selectionMode = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = errorText(e);
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await PictureApi.getPictures(
        recycle: widget.recycle,
        skip: _items.length,
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _hasMore = page.items.isNotEmpty && _items.length < page.total;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  GlobalKey _tileKeyFor(String id) =>
      _tileKeys.putIfAbsent(id, () => GlobalKey());

  void _clearSelection() {
    if (_selectedIds.isEmpty && !_selectionMode) return;
    setState(() {
      _selectedIds.clear();
      _selectionMode = false;
    });
  }

  void _toggleSelection(PictureItem item) {
    setState(() {
      if (!_selectedIds.remove(item.id)) {
        _selectedIds.add(item.id);
      }
      _selectionMode = _selectedIds.isNotEmpty;
    });
  }

  void _selectSingle(PictureItem item) {
    setState(() {
      _selectedIds
        ..clear()
        ..add(item.id);
      _selectionMode = true;
    });
  }

  void _handleTileTap(PictureItem item) {
    if (context.isTouchPlatform) {
      _toggleSelection(item);
      return;
    }
    if (HardwareKeyboard.instance.isControlPressed) {
      _toggleSelection(item);
      return;
    }
    _selectSingle(item);
  }

  void _handleTileLongPress(PictureItem item) {
    setState(() {
      _selectionMode = true;
      _selectedIds.add(item.id);
    });
  }

  // ---------- Windows 左键拖动框选 ----------

  bool _isDesktopMousePrimary(PointerDownEvent event) {
    return !context.isTouchPlatform &&
        event.kind == PointerDeviceKind.mouse &&
        (event.buttons & kPrimaryButton) != 0;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!_isDesktopMousePrimary(event)) return;
    _marqueePointerDown = true;
    _marqueeDragging = false;
    _marqueeAdditive = HardwareKeyboard.instance.isControlPressed;
    _marqueeStart = event.position;
    _marqueeCurrent = event.position;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_marqueePointerDown) return;
    if ((event.buttons & kPrimaryButton) == 0) {
      _cancelMarquee();
      return;
    }
    final start = _marqueeStart;
    if (start == null) return;
    _marqueeCurrent = event.position;
    if (!_marqueeDragging && (event.position - start).distance > 6) {
      _marqueeDragging = true;
    }
    if (_marqueeDragging) {
      setState(() {});
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    if (!_marqueePointerDown) return;
    final start = _marqueeStart;
    final current = event.position;
    final dragging = _marqueeDragging;
    final additive = _marqueeAdditive;
    _marqueePointerDown = false;
    if (!dragging || start == null) {
      _resetMarqueeState();
      return;
    }

    final selectionRect = Rect.fromPoints(start, current);
    final hitIds = <String>{};
    for (final entry in _tileKeys.entries) {
      final tileContext = entry.value.currentContext;
      if (tileContext == null) continue;
      final renderObject = tileContext.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) continue;
      final tileRect =
          renderObject.localToGlobal(Offset.zero) & renderObject.size;
      if (tileRect.overlaps(selectionRect)) {
        hitIds.add(entry.key);
      }
    }

    setState(() {
      if (!additive) _selectedIds.clear();
      _selectedIds.addAll(hitIds);
      _selectionMode = _selectedIds.isNotEmpty;
      _resetMarqueeState();
    });
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (!_marqueePointerDown) return;
    _cancelMarquee();
  }

  void _cancelMarquee() {
    _marqueePointerDown = false;
    if (!mounted) return;
    setState(_resetMarqueeState);
  }

  void _resetMarqueeState() {
    _marqueeDragging = false;
    _marqueePointerDown = false;
    _marqueeStart = null;
    _marqueeCurrent = null;
  }

  Widget _buildMarqueeOverlay(BuildContext context) {
    final start = _marqueeStart;
    final current = _marqueeCurrent;
    final stackContext = _stackKey.currentContext;
    if (start == null || current == null || stackContext == null) {
      return const SizedBox.shrink();
    }
    final renderObject = stackContext.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) {
      return const SizedBox.shrink();
    }
    final localStart = renderObject.globalToLocal(start);
    final localCurrent = renderObject.globalToLocal(current);
    final rect = Rect.fromPoints(localStart, localCurrent);
    final primary = Theme.of(context).colorScheme.primary;
    return Positioned.fromRect(
      rect: rect,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: primary.withValues(alpha: 0.12),
            border: Border.all(color: primary, width: 1.5),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) return const LoadingView(text: '正在加载图库…');
    if (_error != null) return ErrorView(message: _error!, onRetry: reload);
    if (_items.isEmpty) {
      return Stack(
        children: [
          EmptyView(
            icon: Icons.photo_library_outlined,
            text: widget.recycle ? '回收站是空的' : '图库里还没有图片',
          ),
          if (!widget.recycle) _buildFabMenu(),
        ],
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 1200
        ? 6
        : (width >= 900 ? 5 : (width >= 600 ? 4 : 3));
    final showCheckboxes = !context.isTouchPlatform || _selectionMode;

    return Stack(
      key: _stackKey,
      children: [
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: RefreshIndicator(
            onRefresh: reload,
            child: GridView.builder(
              controller: _controller,
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
              physics: const AlwaysScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 1,
              ),
              itemCount: _items.length + (_loadingMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= _items.length) {
                  return const Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  );
                }
                final item = _items[index];
                final selected = _selectedIds.contains(item.id);
                return _GalleryTile(
                  key: _tileKeyFor(item.id),
                  item: item,
                  selected: selected,
                  showCheckbox: showCheckboxes,
                  onTap: () => _handleTileTap(item),
                  onLongPress: () => _handleTileLongPress(item),
                  onPreview: () => showImagePreview(
                    context,
                    url: item.picture,
                    name: item.name,
                  ),
                  onCheckboxTap: () => _toggleSelection(item),
                  onMore: (position) =>
                      _showActions(item, index: index, anchor: position),
                );
              },
            ),
          ),
        ),
        if (_marqueeDragging) _buildMarqueeOverlay(context),
        if (!widget.recycle) _buildFabMenu(),
        if (_selectedIds.isNotEmpty) _buildSelectionMenu(),
      ],
    );
  }

  Widget _buildFabMenu() {
    return Positioned.fill(
      child: ListenableBuilder(
        listenable: PluginManager.instance,
        builder: (context, _) {
          final actions = PluginManager.instance.actionsFor(
            PluginPositions.galleryAdd,
          );
          final pageContext = {
            'posId': PluginPositions.galleryAdd,
            'recycle': widget.recycle,
            'pictureCount': _items.length,
          };
          return FabMenu(
            tooltip: '图库操作',
            heroTag: widget.recycle
                ? 'gallery-recycle-menu'
                : 'gallery-add-menu',
            items: [
              FabMenuItem(
                label: '上传图片',
                icon: Icons.add_photo_alternate_outlined,
                enabled: !_uploading,
                onSelected: _chooseUploadSource,
              ),
              for (final action in actions)
                FabMenuItem(
                  label: action.action.label,
                  icon: pluginIcon(action.action.icon),
                  onSelected: () =>
                      openPluginAction(context, action, pageContext),
                ),
            ],
          );
        },
      ),
    );
  }

  /// 多选操作菜单：只在有选中图片时出现，位置在右下角 FAB 上方。
  Widget _buildSelectionMenu() {
    final count = _selectedIds.length;
    final scheme = Theme.of(context).colorScheme;
    return Positioned(
      right: 16,
      bottom: 88,
      child: Material(
        elevation: 4,
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicWidth(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                child: Text(
                  '已选 $count 张',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
              if (count == 1)
                _GalleryMenuButton(
                  icon: Icons.info_outline,
                  label: '查看详情',
                  onTap: _openSelectedDetail,
                ),
              _GalleryMenuButton(
                icon: widget.recycle
                    ? Icons.delete_forever_outlined
                    : Icons.delete_outline,
                label: widget.recycle ? '彻底删除' : '移入回收站',
                color: scheme.error,
                onTap: _deleteSelected,
              ),
              _GalleryMenuButton(
                icon: Icons.close,
                label: '取消选择',
                onTap: _clearSelection,
              ),
              const SizedBox(height: 4),
            ],
          ),
        ),
      ),
    );
  }

  void _openViewer(int index) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PictureDetailPage(
          items: _items,
          initialIndex: index,
          recycle: widget.recycle,
        ),
      ),
    );
  }

  void _openSelectedDetail() {
    if (_selectedIds.length != 1) return;
    final id = _selectedIds.first;
    final index = _items.indexWhere((item) => item.id == id);
    if (index < 0) return;
    _openViewer(index);
  }

  Future<void> _deleteSelected() async {
    final ids = _selectedIds.toList(growable: false);
    if (ids.isEmpty) return;
    final count = ids.length;
    final ok = await confirmDialog(
      context,
      title: widget.recycle ? '彻底删除' : '移入回收站',
      content: widget.recycle
          ? '将彻底删除选中的 $count 张图片，删除后无法恢复，确定继续？'
          : '将选中的 $count 张图片移入图库回收站？',
      confirmText: widget.recycle ? '删除' : '移入',
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      if (widget.recycle) {
        await PictureApi.deletePermanently(ids);
      } else {
        await PictureApi.moveToRecycleBin(ids);
      }
      if (!mounted) return;
      showToast(context, widget.recycle ? '已删除 $count 张' : '已移入回收站 $count 张');
      _clearSelection();
      await reload();
    } catch (e) {
      if (!mounted) return;
      showToast(context, errorText(e));
    }
  }

  Future<void> _chooseUploadSource() async {
    // 桌面端和其它桌面界面一致：直接打开文件选择，不弹移动端底部抽屉。
    // 平板横屏虽然也超过桌面断点，但它是触摸设备（还有相机），仍走移动端抽屉。
    if (!context.isTouchPlatform && context.isDesktopLayout) {
      await _upload();
      return;
    }
    final source = await showModalBottomSheet<_GalleryUploadSource>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('从相册选择'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_GalleryUploadSource.gallery),
            ),
            if (Platform.isAndroid || Platform.isIOS)
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('拍照'),
                onTap: () =>
                    Navigator.of(sheetContext).pop(_GalleryUploadSource.camera),
              ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    if (source == _GalleryUploadSource.camera) {
      await _capture();
    } else {
      await _upload();
    }
  }

  Future<void> _capture() async {
    if (_uploading) return;
    final picked = await ImagePicker().pickImage(
      source: ImageSource.camera,
      imageQuality: 88,
      maxWidth: 2000,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (bytes.isEmpty) return;
    await _uploadBatch([
      (bytes: bytes, name: picked.name.isEmpty ? 'gallery.jpg' : picked.name),
    ]);
  }

  /// 从相册/文件选择上传。
  ///
  /// 明确用 custom 扩展名过滤并关闭系统压缩，确保 GIF 原文件可以被选中且
  /// 不会被 Android 的媒体压缩转成静态图；后续 [_uploadOne] 再原样上传 GIF。
  Future<void> _upload() async {
    if (_uploading) return;
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: _imageExtensions,
      allowMultiple: true,
      allowCompression: false,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final files = <({Uint8List bytes, String name})>[];
    for (final file in picked.files) {
      var bytes = file.bytes;
      if (bytes == null && file.path != null) {
        bytes = await File(file.path!).readAsBytes();
      }
      if (bytes == null || bytes.isEmpty) continue;
      files.add((bytes: bytes, name: file.name));
    }
    await _uploadBatch(files);
  }

  Future<void> _uploadBatch(
    List<({Uint8List bytes, String name})> files,
  ) async {
    if (files.isEmpty) {
      showToast(context, '没有可上传的图片');
      return;
    }
    setState(() => _uploading = true);
    final totalBytes = files.fold<int>(
      0,
      (sum, file) => sum + file.bytes.length,
    );
    final progress = ValueNotifier<(double, int, int)>((0, 0, 0));
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: ValueListenableBuilder<(double, int, int)>(
            valueListenable: progress,
            builder: (context, value, _) {
              final count =
                  '第 ${(value.$2 + 1).clamp(1, files.length)}/${files.length} 张';
              return TbProgressView(
                label: '正在上传图片',
                value: value.$1 <= 0 ? null : value.$1,
                detail: value.$3 <= 0
                    ? count
                    : '$count · ${formatFileSize(value.$3)}/'
                          '${formatFileSize(totalBytes)}',
              );
            },
          ),
        ),
      ),
    );
    var uploaded = 0;
    var uploadedBytes = 0;
    try {
      for (var index = 0; index < files.length; index++) {
        final file = files[index];
        progress.value = (
          totalBytes == 0 ? 0 : uploadedBytes / totalBytes,
          index,
          uploadedBytes,
        );
        await _uploadOne(
          file.bytes,
          file.name,
          onProgress: (sent, total) {
            if (!mounted) return;
            // 水印重编码后字节数会变，这里统一按「原始大小 × 本文件进度」
            // 折算，保证总进度单调、不会来回跳。
            final fraction = total <= 0 ? 0.0 : (sent / total).clamp(0.0, 1.0);
            final currentBytes = (fraction * file.bytes.length).round();
            final overall = totalBytes == 0
                ? 0.0
                : (uploadedBytes + currentBytes) / totalBytes;
            progress.value = (
              overall.clamp(0.0, 1.0),
              index,
              uploadedBytes + currentBytes,
            );
          },
        );
        uploaded++;
        uploadedBytes += file.bytes.length;
        progress.value = (
          totalBytes == 0 ? 0 : uploadedBytes / totalBytes,
          index + 1,
          uploadedBytes,
        );
      }
      if (!mounted) return;
      // 让圆环把最后一段缓动走完再关，避免「还没到 100% 就消失」。
      progress.value = (1, files.length, totalBytes);
      await Future<void>.delayed(const Duration(milliseconds: 260));
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      showToast(context, '已上传 $uploaded 张');
      await reload();
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      showToast(context, errorText(e));
    } finally {
      progress.dispose();
      if (mounted) setState(() => _uploading = false);
    }
  }

  /// OSS note_v2 → 非空 nonce → 登记图库。
  ///
  /// 上传前先打隐藏水印（学校 + 用户 + 时间），格式随源图：PNG 保持 PNG，
  /// 其余转 JPEG；GIF 动图不加水印、不重编码，原文件按 image/gif 上传。
  Future<void> _uploadOne(
    Uint8List bytes,
    String name, {
    void Function(int sent, int total)? onProgress,
  }) async {
    final userId = await OssApi.fetchUserId();
    final isGif = _isGifFile(bytes, name);
    late final Uint8List uploadBytes;
    late final String uploadName;
    late final String mime;
    if (isGif) {
      uploadBytes = bytes;
      uploadName = _withExtension(name, 'gif');
      mime = 'image/gif';
    } else {
      final stamped = await WatermarkService.stampImage(
        bytes,
        fileName: name,
        userId: userId,
      );
      uploadBytes = stamped.bytes;
      uploadName = _withExtension(name, stamped.extension);
      mime = stamped.mime;
    }
    final url = await OssApi.uploadBytes(
      bytes: uploadBytes,
      fileName: uploadName,
      userId: userId,
      fc: 'note_v2',
      mime: mime,
      onProgress: onProgress,
    );
    final segments = Uri.parse(url).pathSegments;
    final nonce = segments.length >= 2 ? segments[segments.length - 2] : '';
    await PictureApi.addPicture(url, nonce, formatFileSize(uploadBytes.length));
  }

  bool _isGifFile(Uint8List bytes, String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.gif')) return true;
    return bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38;
  }

  /// 把文件名的扩展名换成水印输出的格式。
  String _withExtension(String name, String extension) {
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    return '$base.$extension';
  }

  Future<void> _showActions(
    PictureItem item, {
    required int index,
    Offset? anchor,
  }) async {
    final action = await showAppActions(
      context,
      title: item.name.isEmpty ? '图片操作' : item.name,
      anchor: anchor,
      actions: [
        AppAction(value: 'detail', label: '查看详情', icon: Icons.info_outline),
        AppAction(
          value: 'delete',
          label: widget.recycle ? '彻底删除' : '移入回收站',
          icon: widget.recycle
              ? Icons.delete_forever_outlined
              : Icons.delete_outline,
          danger: true,
        ),
      ],
    );
    if (!mounted || action == null) return;
    if (action == 'detail') {
      _openViewer(index);
      return;
    }
    if (action != 'delete') return;
    final ok = await confirmDialog(
      context,
      title: widget.recycle ? '彻底删除' : '移入回收站',
      content: widget.recycle ? '删除后无法恢复，确定继续？' : '将「${item.name}」移入图库回收站？',
      confirmText: widget.recycle ? '删除' : '移入',
      danger: true,
    );
    if (!ok) return;
    try {
      if (widget.recycle) {
        await PictureApi.deletePermanently([item.id]);
      } else {
        await PictureApi.moveToRecycleBin([item.id]);
      }
      if (!mounted) return;
      showToast(context, widget.recycle ? '已删除' : '已移入回收站');
      _selectedIds.remove(item.id);
      reload();
    } catch (e) {
      if (!mounted) return;
      showToast(context, errorText(e));
    }
  }
}

String galleryImageUrl(String picture) {
  return imageDisplayUrl(absoluteOssUrl(picture));
}

class _GalleryTile extends StatelessWidget {
  const _GalleryTile({
    super.key,
    required this.item,
    required this.selected,
    required this.showCheckbox,
    required this.onTap,
    required this.onLongPress,
    required this.onPreview,
    required this.onCheckboxTap,
    required this.onMore,
  });

  final PictureItem item;
  final bool selected;
  final bool showCheckbox;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onPreview;
  final VoidCallback onCheckboxTap;

  /// 桌面端右键
  final void Function(Offset? position) onMore;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onSecondaryTapDown: (details) => onMore(details.globalPosition),
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: selected
              ? BorderSide(color: scheme.primary, width: 2)
              : BorderSide.none,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            InkWell(
              onTap: onTap,
              onLongPress: onLongPress,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CachedNetworkImage(
                    imageUrl: galleryImageUrl(item.picture),
                    cacheManager: ZyImageCacheManager.instance,
                    fit: BoxFit.cover,
                    placeholder: (_, _) =>
                        const Center(child: CircularProgressIndicator()),
                    errorWidget: (_, _, _) =>
                        const Icon(Icons.broken_image_outlined),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.55),
                        ],
                        stops: const [0.55, 1.0],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 8,
                    right: 36,
                    bottom: 7,
                    child: Text(
                      item.name.isEmpty ? item.sizeText : item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: 5,
              left: 5,
              child: _GalleryPreviewButton(onPressed: onPreview),
            ),
            if (showCheckbox)
              Positioned(
                right: 5,
                bottom: 5,
                child: _GalleryCheckbox(
                  selected: selected,
                  onPressed: onCheckboxTap,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _GalleryPreviewButton extends StatelessWidget {
  const _GalleryPreviewButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '预览',
      child: Material(
        color: Colors.black.withValues(alpha: 0.45),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: const Padding(
            padding: EdgeInsets.all(5),
            child: Icon(Icons.zoom_in, size: 18, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class _GalleryCheckbox extends StatelessWidget {
  const _GalleryCheckbox({required this.selected, required this.onPressed});

  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      checked: selected,
      button: true,
      label: selected ? '取消选择' : '选择图片',
      child: Material(
        color: Colors.white.withValues(alpha: 0.92),
        shape: const CircleBorder(),
        elevation: 1,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Icon(
              selected ? Icons.check_box : Icons.check_box_outline_blank,
              size: 22,
              color: selected ? scheme.primary : Colors.black87,
            ),
          ),
        ),
      ),
    );
  }
}

class _GalleryMenuButton extends StatelessWidget {
  const _GalleryMenuButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final effectiveColor = color ?? Theme.of(context).colorScheme.onSurface;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: effectiveColor),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(fontSize: 13, color: effectiveColor)),
          ],
        ),
      ),
    );
  }
}

enum _GalleryUploadSource { gallery, camera }
