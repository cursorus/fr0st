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

// Badges (unread-count bubbles) are private SBIconBadgeView instances
// parented somewhere inside the icon view's hierarchy — often under
// _iconImageView itself. Once we set masksToBounds=YES on that layer to
// round the icon corners, anything parented under it, badge included,
// gets clipped by the rounded-rect mask.
//
// Rather than guessing a private ivar/selector name for "where the badge
// lives", find it the same reliable way the rest of this file finds icon
// views: walk the subview tree for the known private class SBIconBadgeView
// (stable across iOS versions), then reparent any badge that isn't already
// a direct child of iconView up to iconView itself, preserving its
// on-screen position via convertRect:toView:.
static bool rounded_detach_badges_from_clip(uint64_t iconView)
{
    if (!r_is_objc_ptr(iconView)) return false;

    uint64_t badgeCls = r_class("SBIconBadgeView");
    if (!r_is_objc_ptr(badgeCls)) return false;

    enum { BADGE_CAP = 4 };
    uint64_t badges[BADGE_CAP];
    int n = sb_collect_views(iconView, badgeCls, badges, BADGE_CAP);
    if (n <= 0) return false;

    bool movedAny = false;
    for (int i = 0; i < n; i++) {
        uint64_t badge = badges[i];
        if (!r_is_objc_ptr(badge)) continue;
        if (!r_responds_main(badge, "superview")) continue;

        uint64_t badgeSuperview = r_msg2_main(badge, "superview", 0, 0, 0, 0);
        if (badgeSuperview == iconView) continue; // already outside any clipped subview

        if (!r_is_objc_ptr(badgeSuperview) ||
            !r_responds_main(badge, "frame") ||
            !r_responds_main(badgeSuperview, "convertRect:toView:") ||
            !r_responds_main(iconView, "addSubview:") ||
            !r_responds_main(iconView, "bringSubviewToFront:")) {
            continue;
        }

        struct { double x, y, w, h; } badgeFrame = {0};
        if (!r_msg2_main_struct_ret(badge, "frame",
                &badgeFrame, sizeof(badgeFrame),
                NULL, 0, NULL, 0, NULL, 0, NULL, 0)) {
            continue;
        }

        // Convert badge frame from its current superview's coordinate
        // space into iconView's space so it lands in the same visual spot.
        struct { double x, y, w, h; } convertedFrame = {0};
        if (!r_msg2_main_struct_ret(badgeSuperview, "convertRect:toView:",
                &convertedFrame, sizeof(convertedFrame),
                &badgeFrame, sizeof(badgeFrame),
                &iconView, sizeof(iconView), NULL, 0, NULL, 0)) {
            continue;
        }

        r_msg2_main(iconView, "addSubview:", badge, 0, 0, 0);
        r_msg2_main_raw(badge, "setFrame:",
            &convertedFrame, sizeof(convertedFrame),
            NULL, 0, NULL, 0, NULL, 0);
        r_msg2_main(iconView, "bringSubviewToFront:", badge, 0, 0, 0);
        movedAny = true;
    }

    return movedAny;
}

static bool rounded_apply_to_iconview(uint64_t iconView, float multiplier)
{
    if (!r_is_objc_ptr(iconView)) return false;

    // Get _iconImageView — this is where the actual icon pixels live.
    uint64_t iiv = r_ivar_value(iconView, "_iconImageView");
    if (!r_is_objc_ptr(iiv) && r_responds_main(iconView, "_iconImageView")) {
        iiv = r_msg2_main(iconView, "_iconImageView", 0, 0, 0, 0);
    }
    if (!r_is_objc_ptr(iiv)) return false;

    // Pull any badge out from under whatever it's parented under BEFORE
    // clipping, so it isn't cut off by masksToBounds below.
    rounded_detach_badges_from_clip(iconView);

    // Get the layer of _iconImageView.
    if (!r_responds_main(iiv, "layer")) return false;
    uint64_t layer = r_msg2_main(iiv, "layer", 0, 0, 0, 0);
    if (!r_is_objc_ptr(layer)) return false;

    // Read current bounds to calculate radius from actual icon width.
    struct { double x, y, w, h; } bounds = {0};
    double width = 60.0; // fallback
    if (r_responds_main(layer, "bounds") &&
        r_msg2_main_struct_ret(layer, "bounds",
            &bounds, sizeof(bounds),
            NULL, 0, NULL, 0, NULL, 0, NULL, 0) &&
        bounds.w > 1.0) {
        width = bounds.w;
    }

    double radius = width * (double)multiplier;

    // Apply cornerRadius.
    if (!r_responds_main(layer, "setCornerRadius:")) return false;
    r_msg2_main_raw(layer, "setCornerRadius:",
        &radius, sizeof(radius),
        NULL, 0, NULL, 0, NULL, 0);

    // masksToBounds must be YES or cornerRadius has no visible effect.
    if (r_responds_main(layer, "setMasksToBounds:")) {
        r_msg2_main(layer, "setMasksToBounds:", 1, 0, 0, 0);
    }

    return true;
}

static bool rounded_apply_to_iconview_zero(uint64_t iconView)
{
    if (!r_is_objc_ptr(iconView)) return false;

    uint64_t iiv = r_ivar_value(iconView, "_iconImageView");
    if (!r_is_objc_ptr(iiv) && r_responds_main(iconView, "_iconImageView")) {
        iiv = r_msg2_main(iconView, "_iconImageView", 0, 0, 0, 0);
    }
    if (!r_is_objc_ptr(iiv)) return false;

    if (!r_responds_main(iiv, "layer")) return false;
    uint64_t layer = r_msg2_main(iiv, "layer", 0, 0, 0, 0);
    if (!r_is_objc_ptr(layer)) return false;

    double radius = 0.0;
    if (r_responds_main(layer, "setCornerRadius:")) {
        r_msg2_main_raw(layer, "setCornerRadius:",
            &radius, sizeof(radius),
            NULL, 0, NULL, 0, NULL, 0);
    }
    if (r_responds_main(layer, "setMasksToBounds:")) {
        r_msg2_main(layer, "setMasksToBounds:", 0, 0, 0, 0);
    }

    return true;
}

bool rounded_icons_apply_in_session(float radiusMultiplier)
{
    if (radiusMultiplier <= 0.0f) radiusMultiplier = kRoundedDefaultMultiplier;
    // Clamp: 0.225 = iOS default, 0.5 = full circle (Watch style)
    if (radiusMultiplier > 0.5f) radiusMultiplier = 0.5f;

    uint64_t listViewCls = r_class("SBIconListView");
    uint64_t iconViewCls = r_class("SBIconView");
    if (!r_is_objc_ptr(listViewCls) || !r_is_objc_ptr(iconViewCls)) {
        printf("[ROUNDED] missing class SBIconListView=0x%llx SBIconView=0x%llx\n",
               (unsigned long long)listViewCls,
               (unsigned long long)iconViewCls);
        return false;
    }

    enum { LV_CAP = 64 };
    uint64_t lvs[LV_CAP];
    int nlv = sb_collect_views_in_windows(listViewCls, lvs, LV_CAP);
    if (nlv == 0) {
        printf("[ROUNDED] no SBIconListView visible\n");
        return false;
    }

    int applied = 0;
    int failed  = 0;

    for (int i = 0; i < nlv; i++) {
        enum { IV_CAP = 64 };
        uint64_t ivs[IV_CAP];
        int n = sb_collect_views(lvs[i], iconViewCls, ivs, IV_CAP);
        for (int j = 0; j < n; j++) {
            if (rounded_apply_to_iconview(ivs[j], radiusMultiplier))
                applied++;
            else
                failed++;
        }
    }

    printf("[ROUNDED] apply done lists=%d applied=%d failed=%d multiplier=%.3f\n",
           nlv, applied, failed, (double)radiusMultiplier);
    return applied > 0;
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
    // No persistent RemoteCall state is cached between sessions for this
    // tweak (unlike statbar/nsbar/etc., which keep live-loop handles).
    // This exists only so it can be wired into the shared cleanup table
    // in SettingsViewController.m alongside the other tweaks.
}
