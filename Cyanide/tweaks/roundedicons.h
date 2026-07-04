//
//  roundedicons.h
//  Fr0st — smooth corner radius on every home screen icon.
//  No image replacement. Just shape.
//

#pragma once
#include <Foundation/Foundation.h>

/// Apply rounded corners to all visible SBIconViews.
/// Call once after RemoteCall session is established.
bool rounded_icons_apply_in_session(float radiusMultiplier);

/// Remove rounded corners (restore default).
bool rounded_icons_stop_in_session(void);

/// Drop any cached state before/after a SpringBoard restart (no-op: this
/// tweak holds no persistent cross-session state — it only mutates live
/// CALayer properties on icon views that already exist in the current
/// SpringBoard process).
void roundedicons_forget_remote_state(void);
