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

// CGRect-shaped struct used for all RemoteCall struct-return/struct-arg
// traffic in this file. A single named type is required here: two separately
// declared `struct { double x,y,w,h; }` anonymous structs are DIFFERENT C
// types even with identical layout, so assigning one to another (e.g.
// clipRect = bounds;) is a compile error. Using one named typedef everywhere
// avoids that.
typedef struct {
    double x, y, w, h;
} RICGRect;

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

        RICGRect badgeFrame = {0};
        if (!r_msg2_main_struct_ret(badge, "frame",
                &badgeFrame, sizeof(badgeFrame),
                NULL, 0, NULL, 0, NULL, 0, NULL, 0)) {
            continue;
        }

        // Convert badge frame from its current superview's coordinate
        // space into iconView's space so it lands in the same visual spot.
        RICGRect convertedFrame = {0};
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

    // Defense-in-depth: if a badge/accessory view somehow IS parented under
    // _iconImageView on this iOS version, pull it out before we mask iiv's
    // layer at all — the mask below only covers _frameForVisibleImage, but
    // an unlucky badge position could still fall inside that region.
    rounded_detach_badges_from_clip(iconView);

    if (!r_responds_main(iiv, "layer")) return false;
    uint64_t layer = r_msg2_main(iiv, "layer", 0, 0, 0, 0);
    if (!r_is_objc_ptr(layer)) return false;

    // _iconImageView's own .bounds is often padded larger than the actual
    // icon artwork — that extra margin is where the badge/accessory view
    // visually overlaps. Clipping the FULL bounds (what we did before) also
    // clips that overlap margin, deforming/cutting the badge even though
    // the badge itself is a sibling view (SBIconView's _accessoryView), not
    // a subview of _iconImageView.
    //
    // SBIconView exposes -_frameForVisibleImage, the precise rect (in
    // iconView's own coordinate space) that bounds just the rendered icon
    // artwork, excluding that overlap margin. Prefer masking to that rect
    // (converted into iiv's coordinate space) instead of iiv's full bounds.
    RICGRect bounds = {0};
    bool haveBounds = r_responds_main(layer, "bounds") &&
        r_msg2_main_struct_ret(layer, "bounds",
            &bounds, sizeof(bounds),
            NULL, 0, NULL, 0, NULL, 0, NULL, 0) &&
        bounds.w > 1.0;
    if (!haveBounds) return false;

    RICGRect clipRect = bounds; // fallback: full bounds
    if (r_responds_main(iconView, "_frameForVisibleImage") &&
        r_responds_main(iconView, "convertRect:toView:")) {
        RICGRect visibleFrame = {0};
        if (r_msg2_main_struct_ret(iconView, "_frameForVisibleImage",
                &visibleFrame, sizeof(visibleFrame),
                NULL, 0, NULL, 0, NULL, 0, NULL, 0) &&
            visibleFrame.w > 1.0 && visibleFrame.h > 1.0) {
            RICGRect convertedFrame = {0};
            if (r_msg2_main_struct_ret(iconView, "convertRect:toView:",
                    &convertedFrame, sizeof(convertedFrame),
                    &visibleFrame, sizeof(visibleFrame),
                    &iiv, sizeof(iiv), NULL, 0, NULL, 0) &&
                convertedFrame.w > 1.0 && convertedFrame.h > 1.0) {
                clipRect = convertedFrame;
            }
        }
    }

    double radius = clipRect.w * (double)multiplier;

    // Build a rounded-rect mask sized to clipRect (not necessarily the full
    // layer bounds) and assign it as layer.mask, rather than blanket
    // cornerRadius+masksToBounds on the whole layer. This only clips the
    // icon artwork itself, leaving the badge overlap margin untouched.
    uint64_t maskLayerCls = r_class("CAShapeLayer");
    if (!r_is_objc_ptr(maskLayerCls) || !r_responds_main(maskLayerCls, "layer")) {
        // Fallback to the old blanket approach if CAShapeLayer is somehow
        // unavailable — better a slightly-clipped badge than no rounding.
        if (!r_responds_main(layer, "setCornerRadius:")) return false;
        r_msg2_main_raw(layer, "setCornerRadius:",
            &radius, sizeof(radius), NULL, 0, NULL, 0, NULL, 0);
        if (r_responds_main(layer, "setMasksToBounds:")) {
            r_msg2_main(layer, "setMasksToBounds:", 1, 0, 0, 0);
        }
        return true;
    }

    uint64_t maskLayer = r_msg2_main(maskLayerCls, "layer", 0, 0, 0, 0);
    if (!r_is_objc_ptr(maskLayer)) return false;

    if (r_responds_main(maskLayer, "setFrame:")) {
        r_msg2_main_raw(maskLayer, "setFrame:",
            &clipRect, sizeof(clipRect), NULL, 0, NULL, 0, NULL, 0);
    }
    if (r_responds_main(maskLayer, "setCornerRadius:")) {
        r_msg2_main_raw(maskLayer, "setCornerRadius:",
            &radius, sizeof(radius), NULL, 0, NULL, 0, NULL, 0);
    }
    // Fill color just needs to be opaque for the mask to work; any solid
    // color works since only the alpha channel of a mask layer is used.
    if (r_responds_main(maskLayer, "setBackgroundColor:")) {
        // NULL == no explicit color object; CAShapeLayer/CALayer defaults
        // to an opaque black backingstore fill which is exactly what a mask
        // layer needs (opaque where content should show through).
    }

    if (r_responds_main(layer, "setMask:")) {
        r_msg2_main(layer, "setMask:", maskLayer, 0, 0, 0);
    } else {
        return false;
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
