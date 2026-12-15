# Adds the Cronet product of this repository's Swift package to an app target, so that Xcode embeds Cronet.framework.
# React Native's spm_dependency links it into the module's pod only, and such an app stops at launch in dyld.
# Usage: ruby add_cronet_to_app.rb <App.xcodeproj> <package Git URL> [branch]
require 'xcodeproj'

path, url, branch = ARGV
abort 'usage: add_cronet_to_app.rb <App.xcodeproj> <package Git URL> [branch]' unless url

project = Xcodeproj::Project.open(path)
target = project.targets.find { |t| t.product_type == 'com.apple.product-type.application' }
package = project.new(Xcodeproj::Project::Object::XCRemoteSwiftPackageReference)
package.repositoryURL = url
package.requirement = { 'kind' => 'branch', 'branch' => branch || 'master' }
project.root_object.package_references << package
product = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
product.package = package
product.product_name = 'Cronet'
target.package_product_dependencies << product
build_file = project.new(Xcodeproj::Project::Object::PBXBuildFile)
build_file.product_ref = product
target.frameworks_build_phase.files << build_file
project.save
