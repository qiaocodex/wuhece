/// 文件导入导出的平台适配层。
///
/// Web / 桌面端：file_selector 的打开与保存对话框；
/// 移动端：导出走系统分享面板（可在分享面板里存成文件）；
/// Android 的文件选择入口暂未开启（见 [filePickSupported]）。
library;

export 'file_io_native.dart' if (dart.library.html) 'file_io_web.dart';
