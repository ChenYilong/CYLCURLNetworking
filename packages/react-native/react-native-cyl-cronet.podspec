require "json"

package = JSON.parse(File.read(File.join(__dir__, "package.json")))

Pod::Spec.new do |s|
  s.name         = "react-native-cyl-cronet"
  s.version      = package["version"]
  s.summary      = package["description"]
  s.homepage     = "https://github.com/ChenYilong/CYLCURLNetworking"
  s.license      = package["license"]
  s.author       = "ChenYilong"
  s.platforms    = { :ios => "15.1" }
  s.source       = { :git => "https://github.com/ChenYilong/CYLCURLNetworking.git", :tag => "#{s.version}" }
  s.source_files = "ios/**/*.{h,m,mm,swift}"
  s.swift_version = "5.9"

  install_modules_dependencies(s)

  # CYLCronet and Cronet.xcframework come from the CYLCURLNetworking Swift package
  # (spm_dependency is available in React Native 0.75 and later).
  spm_dependency(s,
    url: "https://github.com/ChenYilong/CYLCURLNetworking.git",
    requirement: { kind: "branch", branch: "master" },
    products: ["CYLCronet"]
  )
end
