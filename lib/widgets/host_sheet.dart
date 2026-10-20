import 'package:flutter/widgets.dart';

/// Closes the sheet or dialog [context] is shown in. Does nothing when the
/// panel is part of a page (the side inspector on wide screens), where a
/// plain pop would close the editor instead.
void closeHostSheet(BuildContext context) {
  if (ModalRoute.of(context) is PopupRoute) Navigator.of(context).pop();
}
