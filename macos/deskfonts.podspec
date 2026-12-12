Pod::Spec.new do |s|
  s.name             = 'deskfonts'
  s.version          = '0.1.0'
  s.summary          = 'Read installed fonts through Core Text.'
  s.description      = 'A Flutter plugin for reading individual installed font faces on macOS.'
  s.homepage         = 'https://github.com/focale-editor/deskfonts'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Focale Editor' => 'https://github.com/focale-editor' }
  s.source           = { :path => '.' }
  s.source_files     = 'deskfonts/Sources/deskfonts/**/*.swift'
  s.dependency 'FlutterMacOS'
  s.frameworks       = 'CoreText'
  s.platform         = :osx, '12.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version    = '5.0'
end
