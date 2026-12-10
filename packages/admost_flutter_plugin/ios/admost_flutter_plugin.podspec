#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html
#
Pod::Spec.new do |s|
  s.name             = 'admost_flutter_plugin'
  s.version          = '1.3.10'
  s.summary          = 'Admost Flutter Plugin'
  s.description      = <<-DESC
Admost Flutter Plugin
                       DESC
  s.homepage         = 'http://admost.com'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Admost Mediation Router' => 'amr@admost.com' }
  s.source           = { :path => '.' }
  s.source_files = 'Classes/**/*'
  s.public_header_files = 'Classes/**/*.h'
  s.platform      = :ios
  s.documentation_url = 'https://admost.github.io/amrios/'
  s.ios.deployment_target = '13.0'
  s.dependency 'Flutter'
  s.dependency 'AMRSDK', '1.5.94'

  s.static_framework = true
  s.swift_version = '5.0'
end
