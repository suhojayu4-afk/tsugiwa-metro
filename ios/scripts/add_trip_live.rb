# Adds the TripLive widget extension (the trip's Live Activity: lock screen
# and Dynamic Island, sources in ios/TripLive) to ios/Runner.xcodeproj and
# embeds it in the app. Run on the build Mac before `flutter build ios`
# (.github/workflows/ios.yml, codemagic.yaml); does nothing when the target
# is already there, so the project in git stays Flutter's own.
#
#   ruby ios/scripts/add_trip_live.rb
require 'xcodeproj'

NAME = 'TripLive'
BUNDLE = 'jp.tsugiwa.tsugiwaMetro.TripLive'
IOS = '16.2'

project_path = File.expand_path('../Runner.xcodeproj', __dir__)
project = Xcodeproj::Project.open(project_path)
app = project.targets.find { |t| t.name == 'Runner' }
runner_group = project.main_group.find_subpath('Runner', false)

# Read marketing version & build number from pubspec.yaml so TripLive matches Runner
# (App Store Connect rejects CFBundleShortVersionString / CFBundleVersion mismatches).
pubspec = File.read(File.expand_path('../../pubspec.yaml', __dir__))
ver_m = pubspec.match(/^version:\s*([^+\s]+)(?:\+(\d+))?/)
pub_ver = ver_m ? ver_m[1] : '1.0.0'
pub_build = (ver_m && ver_m[2]) ? ver_m[2] : '1'

# Ensure PrivacyInfo.xcprivacy (App Store required privacy manifest) is bundled in Runner.
if runner_group && File.exist?(File.expand_path('../Runner/PrivacyInfo.xcprivacy', __dir__))
  has_priv = app.resources_build_phase.files_references.any? { |r| r.path.to_s.end_with?('PrivacyInfo.xcprivacy') }
  unless has_priv
    priv_ref = runner_group.new_reference('PrivacyInfo.xcprivacy')
    app.resources_build_phase.add_file_reference(priv_ref, true)
    puts 'Runner: added PrivacyInfo.xcprivacy'
  end
end

# Ensure localized InfoPlist.strings (ja/ko/en) are bundled in Runner.
lproj_langs = %w[ja ko en].select { |l| File.exist?(File.expand_path("../Runner/#{l}.lproj/InfoPlist.strings", __dir__)) }
if runner_group && !lproj_langs.empty?
  has_l10n = app.resources_build_phase.files_references.any? { |r| r.name == 'InfoPlist.strings' || r.path.to_s.end_with?('InfoPlist.strings') }
  unless has_l10n
    vg = runner_group.new_variant_group('InfoPlist.strings')
    lproj_langs.each do |l|
      ref = vg.new_reference("#{l}.lproj/InfoPlist.strings")
      ref.name = l
    end
    app.resources_build_phase.add_file_reference(vg, true)
    project.root_object.known_regions |= lproj_langs
    puts "Runner: added InfoPlist.strings (#{lproj_langs.join(', ')})"
  end
end

# The app and the extension share one App Group folder: the app saves the
# home-screen widget pictures there, the widgets read them.
app.build_configurations.each do |c|
  c.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
end

# Home-screen widgets (MY駅 / 地下鉄案内 / つぎの電車) live in the same extension.
def ensure_home_widgets(project, ext)
  group = project.main_group.find_subpath(NAME, true)
  unless ext.source_build_phase.files_references.any? { |r| r.path.to_s.end_with?('HomeWidgets.swift') }
    ext.add_file_references([group.new_reference('HomeWidgets.swift')])
    puts "#{NAME}: added HomeWidgets.swift"
  end
  ext.build_configurations.each do |c|
    c.build_settings['CODE_SIGN_ENTITLEMENTS'] = "#{NAME}/#{NAME}.entitlements"
  end
end

if project.targets.any? { |t| t.name == NAME }
  ext = project.targets.find { |t| t.name == NAME }
  ext.build_configurations.each do |c|
    c.build_settings['MARKETING_VERSION'] = pub_ver
    c.build_settings['CURRENT_PROJECT_VERSION'] = pub_build
  end
  ensure_home_widgets(project, ext)
  project.save
  puts "#{NAME}: already in the project (synced version #{pub_ver}+#{pub_build})"
  exit 0
end

ext = project.new_target(:app_extension, NAME, :ios, IOS, nil, :swift)

group = project.main_group.find_subpath(NAME, true)
group.set_source_tree('<group>')
group.set_path(NAME)
attributes = group.new_reference('TripLiveAttributes.swift')
widget = group.new_reference('TripLiveWidget.swift')
group.new_reference('Info.plist')

ext.add_file_references([attributes, widget])
# The app's pixel mini train (body + stripe mask), drawn by the widget.
sprites = %w[mini_car_lead mini_car_lead_stripe mini_car_mid mini_car_mid_stripe].map do |n|
  group.new_reference("#{n}.png")
end
ext.add_resources(sprites)
# The app starts and updates the activity: it needs the attributes too.
app.add_file_references([attributes])
%w[WidgetKit SwiftUI ActivityKit].each { |fw| ext.add_system_framework(fw) }

# The same configurations as the app (Flutter has Debug, Release and Profile).
app.build_configurations.each do |ac|
  next if ext.build_configurations.any? { |c| c.name == ac.name }
  ext.add_build_configuration(ac.name, ac.name == 'Debug' ? :debug : :release)
end
ext.build_configurations.each do |c|
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = BUNDLE
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = "#{NAME}/Info.plist"
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = IOS
  s['SWIFT_VERSION'] = '5.0'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['SKIP_INSTALL'] = 'YES'
  s['MARKETING_VERSION'] = pub_ver
  s['CURRENT_PROJECT_VERSION'] = pub_build
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['CODE_SIGN_STYLE'] = 'Automatic'
end
ensure_home_widgets(project, ext)

# Built before the app and copied into Runner.app/PlugIns. The copy goes
# before Flutter's "Thin Binary" script (after it, Xcode reports a cycle).
app.add_dependency(ext)
embed = app.new_copy_files_build_phase('Embed Foundation Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
file = embed.add_file_reference(ext.product_reference, true)
file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
thin = app.build_phases.index { |p| p.respond_to?(:name) && p.name.to_s.include?('Thin Binary') }
if thin
  app.build_phases.delete(embed)
  app.build_phases.insert(thin, embed)
end

project.save
puts "#{NAME}: added (#{BUNDLE}, iOS #{IOS}+)"
