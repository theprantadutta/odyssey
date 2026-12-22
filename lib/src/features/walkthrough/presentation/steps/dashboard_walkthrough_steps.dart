import 'package:material_ui/material_ui.dart';
import '../../../../common/theme/app_colors.dart';
import '../../data/models/walkthrough_step_model.dart';

/// Builds the walkthrough for the Trips screen: one mark, on 'New trip'.
///
/// It had six. A tour of search and filters means nothing to someone who has
/// one trip or none, and it stood between them and making it.
// Every step carries AppColors.accent: this system has one accent, and the
// tooltip ignores the field anyway. It stays on the model so the step
// definitions do not all need rewriting.
class DashboardWalkthroughSteps {
  DashboardWalkthroughSteps._();

  static List<WalkthroughStep> build({
    required GlobalKey fabKey,
  }) {
    return [
      WalkthroughStep(
        id: 'dashboard_fab',
        targetKey: fabKey,
        title: 'Start a New Adventure',
        description:
            'Ready to plan? Tap here to create a new trip with activities, packing lists, budgets, and more!',
        icon: Icons.add_rounded,
        accentColor: AppColors.accent,
        // Below: this button lives in the header now, not in a floating button
        // at the foot of the screen, so there is nothing above it to sit in.
        preferredPosition: TooltipPosition.below,
      ),
    ];
  }
}
