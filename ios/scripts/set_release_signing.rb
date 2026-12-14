# App Store signing for the release build (.github/workflows/ios-release.yml).
# The project in git signs "automatically" with no team (enough for the
# unsigned test builds); an archive for the App Store needs the team, the
# Apple Distribution certificate and each target's provisioning profile.
# Run after add_trip_live.rb and after the profiles are installed:
#
#   APPLE_TEAM_ID=... APP_PROFILE_NAME=... WIDGET_PROFILE_NAME=... ruby ios/scripts/set_release_signing.rb
require 'xcodeproj'

team = ENV.fetch('APPLE_TEAM_ID')
profiles = {
  'Runner' => ENV.fetch('APP_PROFILE_NAME'),
  'TripLive' => ENV.fetch('WIDGET_PROFILE_NAME'),
}
abort 'APPLE_TEAM_ID is empty' if team.empty?

project = Xcodeproj::Project.open(File.expand_path('../Runner.xcodeproj', __dir__))
profiles.each do |name, profile|
  target = project.targets.find { |t| t.name == name }
  abort "target #{name} is not in the project (run add_trip_live.rb first)" unless target
  abort "no provisioning profile name for #{name}" if profile.empty?
  target.build_configurations.each do |c|
    next if c.name == 'Debug'
    s = c.build_settings
    s['CODE_SIGN_STYLE'] = 'Manual'
    s['DEVELOPMENT_TEAM'] = team
    s['CODE_SIGN_IDENTITY'] = 'Apple Distribution'
    s['CODE_SIGN_IDENTITY[sdk=iphoneos*]'] = 'Apple Distribution'
    s['PROVISIONING_PROFILE_SPECIFIER'] = profile
  end
  puts "#{name}: manual signing with its App Store profile"
end
project.save
