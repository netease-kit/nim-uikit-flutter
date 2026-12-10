// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'dart:io';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:nim_chatkit/extension.dart';
import 'package:nim_chatkit_ui/media/media_bottom_actions.dart';
import 'package:nim_core_v2/nim_core.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';

class PictureViewer extends StatefulWidget {
  const PictureViewer({
    Key? key,
    required this.messages,
    required this.showIndex,
    this.isDialog = false,
  }) : super(key: key);

  final List<NIMMessage> messages;
  final int showIndex;

  /// 是否在 Dialog 中展示（桌面端/Web 端）
  final bool isDialog;

  @override
  State<StatefulWidget> createState() => _PictureViewerState();
}

class _PictureViewerState extends State<PictureViewer> {
  static const int _largeImageSize = 20 * 1024 * 1024;
  static const Set<String> _rawImageExtensions = {
    '3fr',
    'arw',
    'cr2',
    'cr3',
    'dng',
    'iiq',
    'nef',
    'orf',
    'pef',
    'raf',
    'raw',
    'rw2',
    'srw',
    'x3f',
  };

  late List<NIMMessage> _galleryItems;
  late int _currentIndex;
  late final PageController _pageController;

  void _logI(String content) {
    Alog.i(tag: 'ChatKit', moduleName: 'picture view', content: content);
  }

  bool _isRiskyImage(NIMMessage message) {
    final attachment = message.attachment;
    if (attachment is! NIMMessageImageAttachment) {
      return false;
    }

    final sources = [attachment.ext, attachment.name, attachment.url];
    for (final source in sources) {
      if (source == null || source.isEmpty) {
        continue;
      }
      final normalized = source.toLowerCase().split(RegExp(r'[?#]')).first;
      if (_rawImageExtensions.any(normalized.endsWith)) {
        return true;
      }
    }

    final size = attachment.size;
    if (size != null && size >= _largeImageSize) {
      return true;
    }

    final width = attachment.width ?? 0;
    final height = attachment.height ?? 0;
    return width > 0 && height > 0 && width * height >= 24 * 1000 * 1000;
  }

  PhotoViewGalleryPageOptions _buildDeferredItem(NIMMessage message) {
    return PhotoViewGalleryPageOptions.customChild(
      child: const ColoredBox(color: Colors.black),
      heroAttributes: PhotoViewHeroAttributes(
        tag: '${message.messageServerId}${message.messageClientId}',
      ),
      initialScale: PhotoViewComputedScale.contained,
      minScale: PhotoViewComputedScale.contained,
      maxScale: PhotoViewComputedScale.contained * 2,
    );
  }

  PhotoViewGalleryPageOptions _buildItem(BuildContext context, int index) {
    NIMMessage message = _galleryItems[index];
    final isRiskyImage = _isRiskyImage(message);
    // PageView 会提前构建相邻页面。RAW 或超大原图无法生成缩略图，
    // 这里先不创建 ImageProvider，避免相邻页面同时下载和解码原图。
    // 普通图片仍保持相邻页预加载，保留原有翻页体验。
    if (index != _currentIndex && isRiskyImage) {
      return _buildDeferredItem(message);
    }
    NIMMessageImageAttachment attachment =
        message.attachment as NIMMessageImageAttachment;
    String path = attachment.path ?? "";
    _logI('build item index:$index ${message.messageClientId}');
    ImageProvider imageProvider;
    //如果不存在则下载，下载成功之后会调用onMessageStatusChange 的回调，然后更新
    if (!message.isFileDownload()) {
      _logI('to download image -->> ${message.messageClientId}');
      NIMDownloadMessageAttachmentParams params =
          NIMDownloadMessageAttachmentParams(
        attachment: message.attachment!,
        type: NIMDownloadAttachmentType.nimDownloadAttachmentTypeSource,
        thumbSize: NIMSize(),
        messageClientId: message.messageClientId,
      );

      NimCore.instance.storageService.downloadAttachment(params).then((result) {
        if (result.isSuccess) {
          int pos = index;

          if (pos > -1 && mounted) {
            var attachment = message.attachment as NIMMessageImageAttachment;
            attachment.path = result.data;
            _galleryItems[pos].attachment = attachment;
            setState(() {});
            _logI('download finish, update $pos');
          }
        }
      });
    }
    String? url = attachment.url;
    _logI('load from url:$url, path:$path');
    final (decodeWidth, decodeHeight) = _decodeSizeFor(attachment, context);
    final hasLocalFile =
        isRiskyImage && path.isNotEmpty && File(path).existsSync();
    if (isRiskyImage &&
        (decodeWidth != null || decodeHeight != null) &&
        hasLocalFile) {
      imageProvider = ResizeImage(
        FileImage(File(path)),
        width: decodeWidth,
        height: decodeHeight,
        policy: ResizeImagePolicy.fit,
      );
    } else if (isRiskyImage && hasLocalFile) {
      imageProvider = FileImage(File(path));
    } else if (isRiskyImage &&
        url != null &&
        (decodeWidth != null || decodeHeight != null)) {
      imageProvider = ResizeImage(
        CachedNetworkImageProvider(url),
        width: decodeWidth,
        height: decodeHeight,
        policy: ResizeImagePolicy.fit,
      );
    } else if (url != null && (decodeWidth != null || decodeHeight != null)) {
      imageProvider = CachedNetworkImageProvider(
        url,
        maxWidth: decodeWidth,
        maxHeight: decodeHeight,
      );
    } else if (url != null) {
      imageProvider = CachedNetworkImageProvider(url);
    } else if (decodeWidth != null || decodeHeight != null) {
      imageProvider = ResizeImage(
        FileImage(File(path)),
        width: decodeWidth,
        height: decodeHeight,
        policy: ResizeImagePolicy.fit,
      );
    } else {
      imageProvider = FileImage(File(path));
    }
    return PhotoViewGalleryPageOptions(
      imageProvider: imageProvider,
      initialScale: PhotoViewComputedScale.contained,
      minScale: PhotoViewComputedScale.contained,
      maxScale: PhotoViewComputedScale.contained * 2,
      heroAttributes: PhotoViewHeroAttributes(
        tag: '${message.messageServerId}${message.messageClientId}',
      ),
      errorBuilder:
          (BuildContext context, Object error, StackTrace? stackTrace) {
        return Container();
      },
    );
  }

  /// 大图查看最多放大到 2 倍屏宽，按 2 倍物理屏尺寸解码即可，避免整幅原图常驻。
  (int?, int?) _decodeSizeFor(
    NIMMessageImageAttachment attachment,
    BuildContext context,
  ) {
    final mediaQuery = MediaQuery.maybeOf(context);
    if (mediaQuery == null) {
      return (null, null);
    }
    final dpr = mediaQuery.devicePixelRatio;
    final maxWidth = (mediaQuery.size.width * dpr * 2).round();
    final maxHeight = (mediaQuery.size.height * dpr * 2).round();
    final sourceWidth = attachment.width?.toDouble() ?? 0;
    final sourceHeight = attachment.height?.toDouble() ?? 0;
    if (sourceWidth <= 0 || sourceHeight <= 0) {
      // 搜索结果中的附件可能没有宽高，仍限制解码尺寸，避免原图按完整
      // 分辨率进入 Flutter IO 线程。
      return (maxWidth, maxHeight);
    }
    final scale = math.min(
      1.0,
      math.min(maxWidth / sourceWidth, maxHeight / sourceHeight),
    );
    return (
      math.max(1, (sourceWidth * scale).round()),
      math.max(1, (sourceHeight * scale).round()),
    );
  }

  @override
  void initState() {
    super.initState();
    _galleryItems = widget.messages;
    _currentIndex = widget.showIndex > 0 ? widget.showIndex : 0;
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Widget _buildContent() {
    return Stack(
      children: [
        PhotoViewGallery.builder(
          scrollPhysics: const BouncingScrollPhysics(),
          gaplessPlayback: true,
          reverse: true,
          builder: _buildItem,
          itemCount: _galleryItems.length,
          pageController: _pageController,
          onPageChanged: (index) {
            setState(() {
              _currentIndex = index;
            });
          },
        ),
        MediaBottomActionOverlay(_galleryItems[_currentIndex]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isDialog) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          color: Colors.black,
          child: _buildContent(),
        ),
      );
    }
    return Scaffold(
      body: _buildContent(),
    );
  }
}
