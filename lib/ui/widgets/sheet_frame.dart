import 'package:material_ui/material_ui.dart';

import '../../theme.dart';

/// 底部弹窗统一外壳。
///
/// 统一处理三件事：
/// 1. 顶部与状态栏之间固定留出安全距离（无论键盘是否弹出）；
/// 2. 给弹窗高度设上限，输入框随内容变高时由内部滚动，绝不把面板顶出屏幕；
/// 3. 提供拖拽横条与固定底部操作区，让面板更利落。
///
/// 需配合 `showModalBottomSheet(useSafeArea: true, isScrollControlled: true)` 使用：
/// [useSafeArea] 会自动避让状态栏与左右安全区，这里再额外留出 [topGap]。
class SheetFrame extends StatelessWidget {
  const SheetFrame({
    super.key,
    required this.body,
    this.footer,
    this.topGap = 14,
    this.showHandle = true,
    this.horizontalPadding = 20,
    this.expand = false,
  });

  /// 可滚动主体。
  final Widget body;

  /// 固定在底部的操作区（保存 / 确认 / 取消等），不随正文滚走。
  final Widget? footer;

  /// 弹窗顶部与状态栏安全区之间额外的间距。
  final double topGap;

  /// 是否显示顶部拖拽横条。
  final bool showHandle;

  final double horizontalPadding;

  /// 是否撑满可用高度（用于「全屏编辑」模式，同样不会越过状态栏）。
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final double keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return LayoutBuilder(
      builder: (BuildContext ctx, BoxConstraints constraints) {
        // useSafeArea: true 已扣除状态栏高度；此处再扣键盘与额外顶部留白。
        final double maxHeight = (constraints.maxHeight - keyboard - topGap)
            .clamp(160.0, double.infinity);
        return Padding(
          padding: EdgeInsets.only(bottom: keyboard),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            constraints: BoxConstraints(
              minHeight: expand ? maxHeight : 0,
              maxHeight: maxHeight,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (showHandle)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 2),
                    child: Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: kInk.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                Flexible(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        showHandle ? 6 : 12,
                        horizontalPadding,
                        footer == null ? 18 : 4,
                      ),
                      child: body,
                    ),
                  ),
                ),
                if (footer != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      8,
                      horizontalPadding,
                      16,
                    ),
                    child: footer!,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 底部弹窗统一圆角，避免与宣纸底色割裂。
const ShapeBorder kSheetShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
);
