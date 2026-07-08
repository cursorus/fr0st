#!/usr/bin/env python3
"""
fr0st UI patch
Usage: python3 patch.py /path/to/Cyanide/
"""
import re, sys, os

if len(sys.argv) < 2:
    print("Usage: python3 patch.py /path/to/Cyanide/")
    sys.exit(1)

ROOT = sys.argv[1].rstrip("/")

def read(path):
    with open(path, "r", encoding="utf-8") as f:
        return f.read()

def write(path, content):
    with open(path, "w", encoding="utf-8") as f:
        f.write(content)
    print(f"  ok  {os.path.basename(path)}")

def patch(content, old, new, label=""):
    if old not in content:
        print(f"  !!  {label or repr(old[:60])}")
        return content
    return content.replace(old, new, 1)

def remove_method(source, sig):
    idx = source.find(sig)
    if idx == -1:
        print(f"  !!  метод не найден: {sig!r}")
        return source
    line_start = source.rfind('\n', 0, idx) + 1
    brace_idx = source.find('{', idx)
    if brace_idx == -1:
        return source
    depth, i = 0, brace_idx
    while i < len(source):
        if source[i] == '{': depth += 1
        elif source[i] == '}':
            depth -= 1
            if depth == 0: break
        i += 1
    end = i + 1
    while end < len(source) and source[end] == '\n':
        end += 1
    print(f"  ok  удалён {sig.strip()}")
    return source[:line_start] + source[end:]


# ── 1. Main.storyboard ───────────────────────────────────────────────────────
print("\n[storyboard]")
sb_path = os.path.join(ROOT, "Base.lproj/Main.storyboard")
sb = read(sb_path)
sb = patch(sb,
    '                        <segue destination="InsNv001" kind="relationship" relationship="viewControllers" id="InsSg001"/>\n',
    "", "segue Packages")
sb = patch(sb,
    '                        <segue destination="LogNv001" kind="relationship" relationship="viewControllers" id="LogSg001"/>\n',
    "", "segue Log")
for scene_id in ["InsScNav","InsScTv","LogScNav","LogScVc"]:
    pat = (r'\n        <!--(?:Packages|Log)-->\n'
           r'        <scene sceneID="' + scene_id + r'">.*?</scene>')
    new_sb, n = re.subn(pat, "", sb, flags=re.DOTALL)
    if n: sb = new_sb
    else: print(f"  !!  сцена {scene_id}")
sb = patch(sb,
    '\n        <image name="shippingbox.fill" catalog="system" width="128" height="113"/>',
    "", "res shippingbox.fill")
sb = patch(sb,
    '\n        <image name="terminal" catalog="system" width="128" height="106"/>',
    "", "res terminal")
write(sb_path, sb)


# ── 2. SettingsViewController.h — НЕ УДАЛЯЕМ свойство, оставляем заглушку ───
# PackageDetailViewController.m использует installerReturnPackageName,
# поэтому свойство остаётся, но помечается как deprecated (не ломает билд)
print("\n[.h]")
h_path = os.path.join(ROOT, "SettingsViewController.h")
h = read(h_path)
h = patch(h,
    "// When set on a bundle-detail SettingsViewController launched from the\n"
    "// Packages' \"Customize\" row, the nav bar shows a left-side back button\n"
    "// (\"← <package name>\") that pops Settings to root and switches the user\n"
    "// back to the Packages tab — so the install action stays one tap away\n"
    "// after customizing.\n"
    "@property (nonatomic, copy, nullable) NSString *installerReturnPackageName;\n",
    "// Kept for binary compatibility with PackageDetailViewController.\n"
    "@property (nonatomic, copy, nullable) NSString *installerReturnPackageName;\n",
    "installerReturnPackageName comment")
write(h_path, h)


# ── 3. SettingsViewController.m ──────────────────────────────────────────────
print("\n[.m]")
m_path = os.path.join(ROOT, "SettingsViewController.m")
m = read(m_path)

m = patch(m,
    '#import "SettingsViewController.h"\n',
    '#import "SettingsViewController.h"\n#import "LogViewController.h"\n',
    "import LogViewController.h")

m = patch(m,
    "    RootSectionActions,\n    RootSectionTweakBundles,",
    "    RootSectionActions,\n    RootSectionLog,\n    RootSectionTweakBundles,",
    "enum RootSectionLog")

m = patch(m,
    "        case RootSectionActions:        return 4;\n"
    "        case RootSectionTweakBundles:   return (NSInteger)self.tweakBundleRows.count;",
    "        case RootSectionActions:        return 4;\n"
    "        case RootSectionLog:            return 1;\n"
    "        case RootSectionTweakBundles:   return (NSInteger)self.tweakBundleRows.count;",
    "numberOfRows Log")

m = patch(m,
    '        case RootSectionActions:        return @"Quick Actions";\n'
    '        case RootSectionTweakBundles:',
    '        case RootSectionActions:        return @"Quick Actions";\n'
    '        case RootSectionLog:            return @"Log";\n'
    '        case RootSectionTweakBundles:',
    "sectionTitle Log")

m = patch(m,
    "            case RootSectionActions:\n"
    "                indexPath = [NSIndexPath indexPathForRow:indexPath.row inSection:SectionActions];\n"
    "                break;\n"
    "            case RootSectionTweakBundles:\n"
    "                return [self buildBundleCellWithRow:self.tweakBundleRows[indexPath.row] tableView:tableView];",
    "            case RootSectionLog: {\n"
    "                UITableViewCell *lc = [tableView dequeueReusableCellWithIdentifier:@\"bundle\"];\n"
    "                if (!lc) lc = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@\"bundle\"];\n"
    "                lc.imageView.image = [SettingsViewController iconBadgeWithSymbol:@\"terminal\" color:UIColor.systemGreenColor size:29.0];\n"
    "                lc.textLabel.text = @\"Log\";\n"
    "                lc.textLabel.font = [UIFont systemFontOfSize:17.0];\n"
    "                lc.textLabel.textColor = UIColor.labelColor;\n"
    "                lc.accessoryType = UITableViewCellAccessoryDisclosureIndicator;\n"
    "                lc.selectionStyle = UITableViewCellSelectionStyleDefault;\n"
    "                return lc;\n"
    "            }\n"
    "            case RootSectionActions:\n"
    "                indexPath = [NSIndexPath indexPathForRow:indexPath.row inSection:SectionActions];\n"
    "                break;\n"
    "            case RootSectionTweakBundles:\n"
    "                return [self buildBundleCellWithRow:self.tweakBundleRows[indexPath.row] tableView:tableView];",
    "cellForRow Log")

m = patch(m,
    "            case RootSectionActions:\n"
    "                indexPath = [NSIndexPath indexPathForRow:indexPath.row inSection:SectionActions];\n"
    "                break;\n"
    "            case RootSectionInDev:\n"
    "            case RootSectionTweakBundles:",
    "            case RootSectionLog: {\n"
    "                LogViewController *lvc = [[LogViewController alloc] init];\n"
    "                lvc.title = @\"Log\";\n"
    "                [self.navigationController pushViewController:lvc animated:YES];\n"
    "                return;\n"
    "            }\n"
    "            case RootSectionActions:\n"
    "                indexPath = [NSIndexPath indexPathForRow:indexPath.row inSection:SectionActions];\n"
    "                break;\n"
    "            case RootSectionInDev:\n"
    "            case RootSectionTweakBundles:",
    "didSelect Log")

# installInstallerReturnButtonIfNeeded — делаем no-op вместо удаления,
# чтобы не ломать PackageDetailViewController который мог его вызывать
m = patch(m,
    "    [self installInstallerReturnButtonIfNeeded];\n",
    "", "installInstallerReturnButtonIfNeeded call")

m = remove_method(m, "- (void)returnToInstaller")
m = remove_method(m, "- (void)selectBottomTabNamed:(NSString *)title")

# installInstallerReturnButtonIfNeeded — заменяем тело на no-op
old_install = re.search(
    r'- \(void\)installInstallerReturnButtonIfNeeded\n\{.*?\n\}',
    m, re.DOTALL)
if old_install:
    m = m.replace(old_install.group(0),
        "- (void)installInstallerReturnButtonIfNeeded\n{\n    // no-op: Packages tab removed\n}")
    print("  ok  installInstallerReturnButtonIfNeeded → no-op")
else:
    print("  !!  installInstallerReturnButtonIfNeeded не найден")

m = patch(m,
    '@{ @"kind": @"button", @"action": @"repotweaks-open-manager", @"title": @"\U0001f4e6 Open Sources Tab" }',
    '@{ @"kind": @"button", @"action": @"repotweaks-open-manager", @"title": @"Manage Repositories" }',
    "repoTweaks title")

m = patch(m,
    '        if ([action isEqualToString:@"repotweaks-open-manager"]) {\n'
    '            [self selectBottomTabNamed:@"Sources"];\n'
    '        }',
    '        if ([action isEqualToString:@"repotweaks-open-manager"]) {\n'
    '            RepoManagerController *rv = [[RepoManagerController alloc] initWithStyle:UITableViewStyleInsetGrouped];\n'
    '            [self.navigationController pushViewController:rv animated:YES];\n'
    '        }',
    "repotweaks handler")

m = patch(m,
    '    [rows addObject:@{ @"kind": @"button", @"action": @"quickloader-open-sources", @"title": @"Browse Sources" }];\n',
    "", "Browse Sources row")

m = patch(m,
    '        } else if ([action isEqualToString:@"quickloader-open-sources"]) {\n'
    '            [self selectBottomTabNamed:@"Sources"];\n'
    '            return;\n'
    '        } else if ([action isEqualToString:@"quickloader-clear"]) {',
    '        } else if ([action isEqualToString:@"quickloader-clear"]) {',
    "quickloader-open-sources branch")

# ── Баннер ───────────────────────────────────────────────────────────────────
BANNER_ANCHOR = (
    "        self.navigationItem.rightBarButtonItem = respringItem;\n"
    "    }\n"
    "}\n"
    "\n"
    "- (void)navRespringTapped"
)
BANNER_INSERT = (
    "        self.navigationItem.rightBarButtonItem = respringItem;\n"
    "    }\n"
    "    // ── Banner image ─────────────────────────────────────────────────\n"
    "    // Картинку → Assets.xcassets → New Image Set → имя «fr0st_banner»\n"
    "    // Высоту меняй в kFr0stBannerHeight. Нет картинки = нет краша.\n"
    "    if (!self.detailMode) {\n"
    "        static const CGFloat kFr0stBannerHeight = 100.0; // <── МЕНЯЙ ЗДЕСЬ\n"
    "        UIImage *banner = [UIImage imageNamed:@\"fr0st_banner\"];\n"
    "        if (banner) {\n"
    "            UIImageView *biv = [[UIImageView alloc] initWithFrame:\n"
    "                CGRectMake(0, 0, UIScreen.mainScreen.bounds.size.width, kFr0stBannerHeight)];\n"
    "            biv.image = banner;\n"
    "            biv.contentMode = UIViewContentModeScaleAspectFit;\n"
    "            biv.clipsToBounds = YES;\n"
    "            self.tableView.tableHeaderView = biv;\n"
    "        }\n"
    "    }\n"
    "}\n"
    "\n"
    "- (void)navRespringTapped"
)
m = patch(m, BANNER_ANCHOR, BANNER_INSERT, "banner image")

write(m_path, m)


# ── 4. SceneDelegate.m ───────────────────────────────────────────────────────
print("\n[SceneDelegate.m]")
sc_path = os.path.join(ROOT, "SceneDelegate.m")
sc = read(sc_path)
sc = patch(sc,
    "    tab.selectedIndex = 0; // Packages tab",
    "    tab.selectedIndex = 0; // Settings tab",
    "comment")
write(sc_path, sc)

print("\ndone")
