#!/usr/bin/env python3
"""Generate Tsumilog and its monitor, private usage report, and study widget extensions."""
import os, hashlib, shutil
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
TEAM=os.environ.get('TEAM_ID','')
BUILD=os.environ.get('BUILD_NUMBER','1')
VERSION=os.environ.get('MARKETING_VERSION','1.0')
for dest,names in [('TsumilogMonitor',['Shared.swift','WidgetData.swift','TimerNotifications.swift']),('TsumilogReport',['UsageDashboard.swift','GreenTheme.swift','AppleChart.swift']),('TsumilogWidgets',['WidgetData.swift','DogFace.swift','DogSpec.swift','TimerColor.swift','IconMood.swift','GreenTheme.swift','AppleChart.swift']),('TsumilogShield',['Shared.swift','WidgetData.swift','DogFace.swift','DogSpec.swift','IconMood.swift']),('TsumilogShieldAction',['Shared.swift','WidgetData.swift'])]:
 for name in names: shutil.copyfile(ROOT/'Tsumilog'/name,ROOT/dest/name)
preview = (ROOT/'TsumilogWidgets/Widgets.swift').read_text().split('@main struct TsumilogWidgets')[0]
(ROOT/'Tsumilog/WidgetPreview.swift').write_text('#if DEBUG\n'+preview+"""
struct WidgetPreviewPage: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Text("表示見本 · 実際の学習記録ではありません").font(.caption).foregroundStyle(.secondary)
                    Text("小サイズ").font(.headline)
                    StudyWidgetView(entry: .init(date: Date(), data: .sample), previewFamily: .systemSmall).padding(16).frame(width: 168, height: 168)
                        .background(.background, in: RoundedRectangle(cornerRadius: 24))
                    Text("中サイズ").font(.headline)
                    StudyWidgetView(entry: .init(date: Date(), data: .sample), previewFamily: .systemMedium).padding(16).frame(height: 168)
                        .background(.background, in: RoundedRectangle(cornerRadius: 24))
                    Text("ホーム画面を長押し → 編集 → ウィジェットを追加 → WanLock").font(.subheadline).foregroundStyle(.secondary)
                }.padding(24)
            }.background(Color(uiColor: .systemGroupedBackground)).greenNavigationTitle("学習ウィジェット")
        }
    }
}
#endif
""")
targets=[('Tsumilog','com.wanlock.app','APP_PROFILE'),('TsumilogMonitor','com.wanlock.app.monitor','EXT_PROFILE'),('TsumilogReport','com.wanlock.app.report','REPORT_PROFILE'),('TsumilogWidgets','com.wanlock.app.widgets','WIDGET_PROFILE'),('TsumilogShield','com.wanlock.app.shield','SHIELD_PROFILE'),('TsumilogShieldAction','com.wanlock.app.shieldaction','SHIELD_ACTION_PROFILE')]
def uid(s):return hashlib.sha1(s.encode()).hexdigest()[:24].upper()
objects=[]
def add(key,body):objects.append(f'{uid(key)} = {{ {body} }};');return uid(key)
def ref(key):return uid(key)
def arr(values):return '('+','.join(values)+',)'
products=[]; groups=[]; targetids=[]; embed=[]; embedKit=[]; deps=[]
for name,bundle,env in targets:
 isapp=name=='Tsumilog'
 sourceRefs=[]; sourceBuilds=[]; resourceRefs=[];resourceBuilds=[]
 for file in sorted((ROOT/name).glob('*.swift')):
  k=name+'/'+file.name
  sourceRefs.append(add(k,'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = "'+file.name+'"; sourceTree = "<group>";'))
  sourceBuilds.append(add(k+'-build',f'isa = PBXBuildFile; fileRef = {ref(k)};'))
 if isapp or (ROOT/name/'Assets.xcassets').exists():
  for filename,kind in [('Assets.xcassets','folder.assetcatalog')]+([('PrivacyInfo.xcprivacy','text.plist.xml')] if isapp else []):
   k=name+'/'+filename;resourceRefs.append(add(k,f'isa = PBXFileReference; lastKnownFileType = {kind}; path = "{filename}"; sourceTree = "<group>";'))
   resourceBuilds.append(add(k+'-build',f'isa = PBXBuildFile; fileRef = {ref(k)};'))
 product=add(name+'-product',f'isa = PBXFileReference; explicitFileType = "{"wrapper.application" if isapp else "wrapper.extensionkit-extension" if name=="TsumilogReport" else "wrapper.app-extension"}"; includeInIndex = 0; path = "{name}.{"app" if isapp else "appex"}"; sourceTree = BUILT_PRODUCTS_DIR;');products.append(product)
 groups.append(add(name+'-group',f'isa = PBXGroup; children = {arr(sourceRefs+resourceRefs)}; path = {name}; sourceTree = "<group>";'))
 sources=add(name+'-sources',f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = {arr(sourceBuilds)}; runOnlyForDeploymentPostprocessing = 0;')
 frameworks=add(name+'-frameworks','isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;')
 resources=add(name+'-resources',f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = {arr(resourceBuilds) if resourceBuilds else "()"}; runOnlyForDeploymentPostprocessing = 0;')
 profile=os.environ.get(env,'')
 signing=f'DEVELOPMENT_TEAM = {TEAM}; CODE_SIGN_STYLE = Automatic;' if TEAM else 'CODE_SIGNING_ALLOWED = NO;'
 identity=os.environ.get('SIGN_IDENTITY','Apple Distribution')
 if profile:signing=f'DEVELOPMENT_TEAM = {TEAM}; CODE_SIGN_STYLE = Manual; CODE_SIGN_IDENTITY = "{identity}"; PROVISIONING_PROFILE_SPECIFIER = "{profile}";'
 settings=f'{signing} CURRENT_PROJECT_VERSION = {BUILD}; MARKETING_VERSION = {VERSION}; PRODUCT_BUNDLE_IDENTIFIER = {bundle}; PRODUCT_NAME = "$(TARGET_NAME)"; TARGETED_DEVICE_FAMILY = 1; CODE_SIGN_ENTITLEMENTS = {name}/{name}.entitlements; INFOPLIST_FILE = {name}/Info.plist; GENERATE_INFOPLIST_FILE = {"NO" if isapp else "YES"}; LD_RUNPATH_SEARCH_PATHS = "@executable_path/Frameworks @executable_path/../../Frameworks";'
 settings+= ' ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon; ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "AppIconHappy AppIconSad AppIconFocused AppIconRelaxed AppIconSleepy"; ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = YES; ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;' if isapp else ' APPLICATION_EXTENSION_API_ONLY = YES; SKIP_INSTALL = YES;'
 configs=[]
 for config in ['Debug','Release']:configs.append(add(name+'-'+config,f'isa = XCBuildConfiguration; buildSettings = {{{settings}}}; name = {config};'))
 cfglist=add(name+'-configs',f'isa = XCConfigurationList; buildConfigurations = {arr(configs)}; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
 phases=[sources,frameworks,resources]
 if isapp:phases.extend([ref('embed'), ref('embed-kit')])
 else:
  (embedKit if name=='TsumilogReport' else embed).append(add(name+'-embed',f'isa = PBXBuildFile; fileRef = {product}; settings = {{ ATTRIBUTES = (RemoveHeadersOnCopy,); }};'))
  proxy=add(name+'-proxy',f'isa = PBXContainerItemProxy; containerPortal = {ref("project")}; proxyType = 1; remoteGlobalIDString = {ref(name+"-target")}; remoteInfo = {name};')
  deps.append(add(name+'-dep',f'isa = PBXTargetDependency; target = {ref(name+"-target")}; targetProxy = {proxy};'))
 targetids.append(add(name+'-target',f'isa = PBXNativeTarget; buildConfigurationList = {cfglist}; buildPhases = {arr(phases)}; buildRules = (); dependencies = {"__APP_DEPS__" if isapp else "()"}; name = {name}; productName = {name}; productReference = {product}; productType = "{"com.apple.product-type.application" if isapp else "com.apple.product-type.extensionkit-extension" if name=="TsumilogReport" else "com.apple.product-type.app-extension"}";'))
add('embed',f'isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = ""; dstSubfolderSpec = 13; files = {arr(embed)}; name = "Embed App Extensions"; runOnlyForDeploymentPostprocessing = 0;')
add('embed-kit',f'isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = "$(EXTENSIONS_FOLDER_PATH)"; dstSubfolderSpec = 16; files = {arr(embedKit)}; name = "Embed ExtensionKit Extensions"; runOnlyForDeploymentPostprocessing = 0;')
productgroup=add('products',f'isa = PBXGroup; children = {arr(products)}; name = Products; sourceTree = "<group>";')
rootgroup=add('root',f'isa = PBXGroup; children = {arr(groups+[productgroup])}; sourceTree = "<group>";')
common='ALWAYS_SEARCH_USER_PATHS = NO; CLANG_ENABLE_MODULES = YES; CLANG_ENABLE_OBJC_ARC = YES; SDKROOT = iphoneos; IPHONEOS_DEPLOYMENT_TARGET = 17.0; SWIFT_VERSION = 5.0;'
pc=[]
for config in ['Debug','Release']:
 extra='SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG; SWIFT_OPTIMIZATION_LEVEL = "-Onone"; DEBUG_INFORMATION_FORMAT = dwarf;' if config=='Debug' else 'SWIFT_OPTIMIZATION_LEVEL = "-O"; SWIFT_COMPILATION_MODE = wholemodule; DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym"; VALIDATE_PRODUCT = YES;'
 pc.append(add('project-'+config,f'isa = XCBuildConfiguration; buildSettings = {{{common} {extra}}}; name = {config};'))
projcfg=add('project-configs',f'isa = XCConfigurationList; buildConfigurations = {arr(pc)}; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
add('project',f'isa = PBXProject; attributes = {{ BuildIndependentTargetsInParallel = 1; LastUpgradeCheck = 2660; }}; buildConfigurationList = {projcfg}; compatibilityVersion = "Xcode 14.0"; developmentRegion = ja; knownRegions = (ja,en,Base); mainGroup = {rootgroup}; productRefGroup = {productgroup}; projectDirPath = ""; projectRoot = ""; targets = {arr(targetids)};')
p=ROOT/'Tsumilog.xcodeproj';(p/'xcshareddata/xcschemes').mkdir(parents=True,exist_ok=True)
text='// !$*UTF8*$!\n{archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n'+'\n'.join(objects)+'\n}; rootObject = '+ref('project')+';}'
(p/'project.pbxproj').write_text(text.replace('__APP_DEPS__',arr(deps)))
buildref=f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ref("Tsumilog-target")}" BuildableName="Tsumilog.app" BlueprintName="Tsumilog" ReferencedContainer="container:Tsumilog.xcodeproj"/>'
(p/'xcshareddata/xcschemes/Tsumilog.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2660" version="1.7"><BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{buildref}</BuildActionEntry></BuildActionEntries></BuildAction><LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.PosixSpawn" launchStyle="0" useCustomWorkingDirectory="NO"><BuildableProductRunnable runnableDebuggingMode="0">{buildref}</BuildableProductRunnable></LaunchAction><ProfileAction buildConfiguration="Release"><BuildableProductRunnable runnableDebuggingMode="0">{buildref}</BuildableProductRunnable></ProfileAction><AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/></Scheme>''')
print(f'Generated Tsumilog.xcodeproj: {len(targets)} targets, build {BUILD}')
