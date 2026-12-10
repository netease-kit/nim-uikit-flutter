// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:nim_chatkit_ui/chat_kit_client.dart';
import 'package:nim_chatkit_ui/helper/thumb_helper.dart';
import 'package:nim_core_v2/nim_core.dart';

class ChatThumbView extends StatefulWidget {
  const ChatThumbView({
    Key? key,
    required this.message,
    required this.radius,
    this.height,
    this.width,
    this.onTap,
    this.thumbFromRemote = true,
  }) : super(key: key);

  final NIMMessage message;
  final BorderRadius radius;
  final Function()? onTap;

  final bool thumbFromRemote;

  final int? height;

  final int? width;

  /// 原图下载进度文案。
  @visibleForTesting
  static String downloadProgressLabel(double? progress) {
    if (progress == null) {
      return '';
    }
    final percent = (progress * 100).clamp(0, 100);
    return '${percent.toStringAsFixed(0)}%';
  }

  @override
  State<StatefulWidget> createState() => _ChatThumbViewState();
}

class _ChatThumbViewState extends State<ChatThumbView> {
  static const double _maxThumbExtent = 222;

  _isSelf() {
    return widget.message.isSelf == true;
  }

  //发送的时候本地路径保存，Android 端在发送成功后会将文件copy到缓存，
  // 导致本地Path变更，图片会闪烁，此字段不更新，解决发送消息后闪烁问题
  String? _localPath;

  String? _localFileExistsPath;
  bool? _localFileExists;

  /// 缩略图请求被图片服务拒绝（例如 RAW 大图不支持图片处理）时置位，
  /// 之后改为下载原图并从文件解码。
  bool _thumbLoadFailed = false;

  StreamSubscription<FileResponse>? _originalDownload;

  /// 下载完成后的原图文件，交给 Image.file 按目标尺寸解码，避免把整个
  /// 原图读进 Dart 堆。
  File? _originalFile;

  double? _downloadProgress;

  bool _originalLoadFailed = false;

  double _getImageRatio() {
    var attachment;
    if (widget.message.attachment is NIMMessageImageAttachment) {
      attachment = widget.message.attachment as NIMMessageImageAttachment;
    } else if (widget.message.attachment is NIMMessageVideoAttachment) {
      attachment = widget.message.attachment as NIMMessageVideoAttachment;
    }
    if (attachment.width != null &&
        attachment.width != 0 &&
        attachment.height != null &&
        attachment.height != 0) {
      return attachment.width! / attachment.height!;
    }
    return 1.0;
  }

  Widget _placeHolder(double aspectRatio, {double? width}) {
    final imagePlaceHolder =
        ChatKitClient.instance.chatUIConfig.imagePlaceHolder;
    if (imagePlaceHolder != null) {
      return imagePlaceHolder.call(aspectRatio, width: width);
    }
    return Container(
      width: width,
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: Container(
          decoration: const BoxDecoration(color: Colors.black26),
        ),
      ),
    );
  }

  Widget getImage(Widget image) {
    return Container(
      width: widget.width?.toDouble(),
      height: widget.height?.toDouble(),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xffe2e5e8), width: 1),
        borderRadius: widget.radius,
      ),
      child: ClipRRect(
        borderRadius: widget.radius,
        child: GestureDetector(
          onTap: widget.onTap,
          child: Hero(
            tag:
                '${widget.message.messageServerId}${widget.message.messageClientId}',
            child: image,
          ),
        ),
      ),
    );
  }

  Widget _networkImage(String url, {int? memCacheWidth, int? memCacheHeight}) {
    return getImage(
      CachedNetworkImage(
        imageUrl: url,
        cacheKey: url,
        memCacheWidth: memCacheWidth,
        memCacheHeight: memCacheHeight,
        placeholder: (context, url) => _placeHolder(_getImageRatio()),
        // 图片服务返回坏图或下载到损坏的缓存文件时，解码会抛
        // “Could not decompress image”。这里展示占位图，避免异常冒泡到
        // Flutter 的 image resource service，图片其他能力保持不变。
        errorWidget: (context, url, error) {
          // 缩略图地址被图片服务拒绝时，改用原图：先下载（带进度），
          // 下载完成后从文件按目标尺寸解码，避免阻塞列表。
          if (!_thumbLoadFailed) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                setState(() => _thumbLoadFailed = true);
              }
            });
          }
          return _placeHolder(_getImageRatio());
        },
        fit: BoxFit.fitWidth,
        fadeInDuration: const Duration(milliseconds: 0),
      ),
    );
  }

  /// 下载原图（带进度）并从文件按目标尺寸解码。
  ///
  /// 下载和解码都在后台线程完成，列表滚动不阻塞；解码期间显示进度。
  Widget _buildOriginalImage(
    String url, {
    int? decodeWidth,
    int? decodeHeight,
  }) {
    if (url.isEmpty) {
      return _placeHolder(_getImageRatio());
    }
    if (_originalFile != null) {
      // 没有宽高信息时兜底限制解码宽度，避免按原图全尺寸解码。
      final cacheWidth = decodeWidth ??
          (decodeHeight == null
              ? (_maxThumbExtent *
                      (MediaQuery.maybeOf(context)?.devicePixelRatio ?? 3.0))
                  .round()
              : null);
      return getImage(
        Image.file(
          _originalFile!,
          fit: BoxFit.fitWidth,
          cacheWidth: cacheWidth,
          cacheHeight: decodeHeight,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || frame != null) {
              return child;
            }
            // 大图解码耗时较长，解码期间继续展示进度，避免看起来卡死。
            return _progressPlaceHolder(null);
          },
          errorBuilder: (context, error, stackTrace) {
            return _placeHolder(_getImageRatio());
          },
        ),
      );
    }
    if (_originalLoadFailed) {
      return _placeHolder(_getImageRatio());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _startOriginalDownload(url);
      }
    });
    return _progressPlaceHolder(_downloadProgress);
  }

  void _startOriginalDownload(String url) {
    if (_originalDownload != null || _originalFile != null) {
      return;
    }
    _originalDownload = DefaultCacheManager()
        .getFileStream(url, key: url, withProgress: true)
        .listen(
      _onOriginalDownloadEvent,
      onError: (Object error) {
        if (!mounted) {
          return;
        }
        setState(() => _originalLoadFailed = true);
      },
    );
  }

  void _onOriginalDownloadEvent(FileResponse event) {
    if (!mounted) {
      return;
    }
    if (event is DownloadProgress) {
      setState(() => _downloadProgress = event.progress);
    } else if (event is FileInfo) {
      setState(() {
        _originalFile = event.file;
        _downloadProgress = 1;
      });
    }
  }

  Widget _progressPlaceHolder(double? progress) {
    final label = ChatThumbView.downloadProgressLabel(progress);
    return Stack(
      alignment: Alignment.center,
      children: [
        _placeHolder(_getImageRatio()),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: progress,
              ),
            ),
            if (label.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                label,
                style: const TextStyle(fontSize: 10),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _localImage(
    String path, {
    int? cacheWidth,
    int? cacheHeight,
  }) {
    return getImage(
      Image.file(
        File(path),
        fit: BoxFit.fitWidth,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        errorBuilder: (context, error, stackTrace) {
          // 文件可能已被清理；失效后按网络图兜底，避免每帧同步探测。
          if (_localFileExists != false) {
            _localFileExists = false;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() {});
            });
          }
          return _placeHolder(_getImageRatio());
        },
      ),
    );
  }

  /// 只约束长边，保持源图比例；GIF 不做缩放以保留动画。
  (int?, int?) _decodeSizeFor(Size? size, double dpr) {
    if (size == null || dpr <= 0) {
      return (null, null);
    }
    if (size.width >= size.height) {
      return ((size.width * dpr).round(), null);
    }
    return (null, (size.height * dpr).round());
  }

  bool _isGif(String source) {
    final lower = source.toLowerCase();
    return lower.endsWith('.gif') || lower.contains('.gif?');
  }

  Size? _getPictureDisplaySize() {
    final attachment = widget.message.attachment;
    if (attachment is! NIMMessageImageAttachment) return null;
    final width = attachment.width?.toDouble() ?? 0;
    final height = attachment.height?.toDouble() ?? 0;
    if (width <= 0 || height <= 0) return null;

    final scale = math.min(
      1.0,
      math.min(_maxThumbExtent / width, _maxThumbExtent / height),
    );
    return Size(width * scale, height * scale);
  }

  Widget _imageBuilder({int? decodeWidth, int? decodeHeight}) {
    if (widget.message.attachment is NIMMessageImageAttachment) {
      return _imageBuilderForPicture(
        decodeWidth: decodeWidth,
        decodeHeight: decodeHeight,
      );
    } else if (widget.message.attachment is NIMMessageVideoAttachment) {
      return _imageBuilderForVideo(
        decodeWidth: decodeWidth,
        decodeHeight: decodeHeight,
      );
    }
    return _placeHolder(1);
  }

  Widget _imageBuilderForVideo({int? decodeWidth, int? decodeHeight}) {
    final url = _getUrlForVideo();
    if (widget.thumbFromRemote && url.isNotEmpty) {
      final gif = _isGif(url);
      return _networkImage(
        url,
        memCacheWidth: gif ? null : decodeWidth,
        memCacheHeight: gif ? null : decodeHeight,
      );
    }
    return _placeHolder(_getImageRatio());
  }

  Widget _imageBuilderForPicture({int? decodeWidth, int? decodeHeight}) {
    final url = _getUrlForImage();
    if (!_isSelf() && url.isNotEmpty) {
      if (_thumbLoadFailed) {
        return _buildOriginalImage(
          _getOriginalUrlForImage(),
          decodeWidth: decodeWidth,
          decodeHeight: decodeHeight,
        );
      }
      final gif = _isGif(url);
      return _networkImage(
        url,
        memCacheWidth: gif ? null : decodeWidth,
        memCacheHeight: gif ? null : decodeHeight,
      );
    }

    final path = _getPathForImage();
    if (_fileExistCheck(path)) {
      final gif = _isGif(path);
      return _localImage(
        path,
        cacheWidth: gif ? null : decodeWidth,
        cacheHeight: gif ? null : decodeHeight,
      );
    }
    final gif = _isGif(url);
    return _networkImage(
      url,
      memCacheWidth: gif ? null : decodeWidth,
      memCacheHeight: gif ? null : decodeHeight,
    );
  }

  String _getPathForImage() {
    if (_localPath?.isNotEmpty == true) {
      return _localPath!;
    }
    if (widget.message.attachment is NIMMessageImageAttachment) {
      NIMMessageImageAttachment attachment =
          widget.message.attachment as NIMMessageImageAttachment;
      var path = attachment.path ?? "";
      if (widget.message.isSelf == true) {
        _localPath = path;
      }
      return path;
    }
    return "";
  }

  String _getUrlForImage() {
    if (widget.message.attachment is NIMMessageImageAttachment) {
      NIMMessageImageAttachment attachment =
          widget.message.attachment as NIMMessageImageAttachment;
      var thumbUrl = ThumbHelper.makeImageThumbUrl(
        context,
        attachment.url ?? '',
        attachment.width ?? 0,
        attachment.height ?? 0,
      );
      return thumbUrl ?? "";
    }
    return "";
  }

  String _getOriginalUrlForImage() {
    if (widget.message.attachment is NIMMessageImageAttachment) {
      NIMMessageImageAttachment attachment =
          widget.message.attachment as NIMMessageImageAttachment;
      return attachment.url ?? '';
    }
    return '';
  }

  String _getUrlForVideo() {
    if (widget.message.attachment is NIMMessageVideoAttachment) {
      NIMMessageVideoAttachment attachment =
          widget.message.attachment as NIMMessageVideoAttachment;
      var thumbUrl = ThumbHelper.makeVideoThumbUrl(attachment.url);
      return thumbUrl ?? "";
    }
    return "";
  }

  bool _fileExistCheck(String path) {
    if (path.isEmpty) {
      _localPath = '';
      return false;
    }
    if (_localFileExistsPath != path) {
      final exists = File(path).existsSync();
      // 只缓存“存在”，不存在时下次构建继续探测，避免文件稍后生成后一直走占位。
      if (exists) {
        _localFileExistsPath = path;
        _localFileExists = true;
      }
      return exists;
    }
    final exist = _localFileExists == true;
    //localPath置为无效
    if (!exist) {
      _localPath = '';
    }
    return exist;
  }

  @override
  void didUpdateWidget(covariant ChatThumbView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.message, widget.message)) {
      _localFileExistsPath = null;
      _localFileExists = null;
      _originalDownload?.cancel();
      _originalDownload = null;
      _originalFile = null;
      _downloadProgress = null;
      _originalLoadFailed = false;
      _thumbLoadFailed = false;
    }
  }

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _originalDownload?.cancel();
    _originalDownload = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pictureSize = _getPictureDisplaySize();
    final dpr = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;
    final (decodeWidth, decodeHeight) = _decodeSizeFor(pictureSize, dpr);
    return Container(
      width: widget.width?.toDouble() ?? pictureSize?.width,
      height: widget.height?.toDouble() ?? pictureSize?.height,
      constraints: const BoxConstraints(
        maxWidth: _maxThumbExtent,
        maxHeight: _maxThumbExtent,
      ),
      child: _imageBuilder(
        decodeWidth: decodeWidth,
        decodeHeight: decodeHeight,
      ),
    );
  }
}
