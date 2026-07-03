//
//  roundedicons.m
//  Fr0st — smooth corner radius on every home screen icon.
//
//  Architecture mirrors themer.m: uses sb_walk to collect
//  all SBIconViews, then applies cornerRadius to _iconImageView.layer.
//  No image swapping. No overlays. Just shape.
//

#import "roundedicons.h"
#import "remote_objc.h"
#import "sb_walk.h"
#import "../TaskRop/RemoteCall.h"

#import <Foundation/Foundation.h>
#import <stdio.h>

// Default radius multiplier — matches Apple's superellipse (~22.5% of width).
// iOS default icon corner = ~27%, Apple Watch = ~50% (full circle).
static const float kRoundedDefaultMultiplier = 0.225f;

static bool rounded_detach_badge_from_clip(uint64_t iconView, uint64_t iiv)
{
    // Badge (unread-count bubble) is often a subview of _iconImageView.
    // Once masksToBounds=YES rounds the icon corners, the badge gets clipped
    // too. Fix: move it up to iconView before clipping, preserving position.
    if (!r_is_objc_ptr(iconView) || !r_is_objc_ptr(iiv)) return false;
    if (!r_responds_main(iconView, "_badgeView")) return false;

    uint64_t badge = r_msg2_main(iconView, "_badgeView", 0, 0, 0, 0);
    if (!r_is_objc_ptr(badge)) return false;
    if (!r_responds_main(badge, "superview")) return false;

    uint64_t badgeSuperview = r_msg2_main(badge, "superview", 0, 0, 0, 0);
    if (badgeSuperview != iiv) return true; // not parented under iiv; nothing to do

    if (!r_responds_main(badge, "frame") || !r_responds_main(iiv, "convertRect:toView:") ||
        !r_responds_main(iconView, "addSubview:") || !r_responds_main(iconView, "bringSubviewToFront:")) {
        return false;
    }

    struct { double x, y, w, h; } badgeFrame = {0};
    if (!r_msg2_main_struct_ret(badge, "frame",
            &badgeFrame, sizeof(badgeFrame),
            NULL, 0, NULL, 0, NULL, 0, NULL, 0)) {
        return false;
    }

    struct { double x, y, w, h; } convertedFrame = {0};
    if (!r_msg2_main_struct_ret(iiv, "convertRect:toView:",
            &convertedFrame, sizeof(convertedFrame),
            &badgeFrame, sizeof(badgeFrame),
            &iconView, sizeof(iconView), NULL, 0, NULL, 0)) {
        return false;
    }

    r_msg2_main(iconView, "addSubview:", badge, 0, 0, 0);
    r_msg2_main_raw(badge, "setFrame:",
        &convertedFrame, sizeof(convertedFrame),
        NULL, 0, NULL, 0, NULL, 0);
    r_msg2_main(iconView, "bringSubviewToFront:", badge, 0, 0, 0);

    return true;
}

static bool rounded_apply_to_iconview(uint64_t iconView, float multiplier)
{
    if (!r_is_objc_ptr(iconView)) return false;

    uint64_t iiv = r_ivar_value(iconView, "_iconImageView");
    if (!r_is_objc_ptr(iiv) && r_responds_main(iconView, "_iconImageView")) {
        iiv = r_msg2_main(iconView, "_iconImageView", 0, 0, 0, 0);
    }
    if (!r_is_objc_ptr(iiv)) return false;

    // Pull badge out from under _iconImageView BEFORE clipping.
    rounded_detach_badge_from_clip(iconView, iiv);

    if (!r_responds_main(iiv, "layer")) return false;
    uint64_t layer = r_msg2_main(iiv, "layer", 0, 0, 0, 0);
    if (!r_is_objc_ptr(layer)) return false;

    struct { double x, y, w, h; } bounds = {0};
    double width = 60.0;
    if (r_responds_main(layer, "bounds") &&
        r_msg2_main_struct_ret(layer, "bounds",
            &bounds, sizeof(bounds),
            NULL, 0, NULL, 0, NULL, 0, NULL, 0) &&
        bounds.w > 1.0) {
        width = bounds.w;
    }

    double radius = width * (double)multiplier;

    if (!r_responds_main(layer, "setCornerRadius:")) return false;
    r_msg2_main_raw(layer, "setCornerRadius:",
        &radius, sizeof(radius),
        NULL, 0, NULL, 0, NULL, 0);

    if (r_responds_main(layer, "setMasksToBounds:")) {
        r_msg2_main(layer, "setMasksToBounds:", 1, 0, 0, 0);
    }

    return true;
}


bool rounded_icons_stop_in_session(void)
{
    uint64_t listViewCls = r_class("SBIconListView");
    uint64_t iconViewCls = r_class("SBIconView");
    if (!r_is_objc_ptr(listViewCls) || !r_is_objc_ptr(iconViewCls)) return false;

    enum { LV_CAP = 64 };
    uint64_t lvs[LV_CAP];
    int nlv = sb_collect_views_in_windows(listViewCls, lvs, LV_CAP);
    if (nlv == 0) return false;

    int cleared = 0;
    for (int i = 0; i < nlv; i++) {
        enum { IV_CAP = 64 };
        uint64_t ivs[IV_CAP];
        int n = sb_collect_views(lvs[i], iconViewCls, ivs, IV_CAP);
        for (int j = 0; j < n; j++) {
            if (rounded_apply_to_iconview_zero(ivs[j]))
                cleared++;
        }
    }

    printf("[ROUNDED] stop cleared=%d\n", cleared);
    return cleared > 0;
}

void roundedicons_forget_remote_state(void)
{
    // No persistent RemoteCall state cached between sessions for this tweak.
}

