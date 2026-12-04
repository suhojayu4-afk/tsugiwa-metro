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
if project.targets.any? { |t| t.name == NAME }
  puts "#{NAME}: already in the project"
  exit 0
end

app = project.targets.find { |t| t.name == 'Runner' }
ext = project.new_target(:app_extension, NAME, :ios, IOS, nil, :swift)

group = project.main_group.find_subpath(NAME, true)
group.set_source_tree('<group>')
group.set_path(NAME)
attributes = group.new_reference('TripLiveAttributes.swift')
widget = group.new_reference('TripLiveWidget.swift')
group.new_reference('Info.plist')

ext.add_file_references([attributes, widget])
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
  s['MARKETING_VERSION'] = '1.0'
  s['CURRENT_PROJECT_VERSION'] = '1'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['CODE_SIGN_STYLE'] = 'Automatic'
end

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
