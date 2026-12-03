#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint tlt_webview_bridge.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'tlt_webview_bridge'
  s.version          = '0.0.1'
  s.summary          = 'Document-start script, origin-checked messages and keep-screen-on for webview_flutter.'
  s.description      = <<-DESC
In-repo plugin of the Torah Learning Tools family app (apps/family). Not published.
                       DESC
  s.homepage         = 'http://example.com'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Your Company' => 'email@example.com' }
  s.source           = { :path => '.' }
  s.source_files = 'tlt_webview_bridge/Sources/tlt_webview_bridge/**/*'
  s.dependency 'Flutter'
  s.frameworks = 'WebKit'
  s.platform = :ios, '15.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'

  # If your plugin requires a privacy manifest, for example if it uses any
  # required reason APIs, update the PrivacyInfo.xcprivacy file to describe your
  # plugin's privacy impact, and then uncomment this line. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  # s.resource_bundles = {'tlt_webview_bridge_privacy' => ['tlt_webview_bridge/Sources/tlt_webview_bridge/PrivacyInfo.xcprivacy']}
end
