# Not a CocoaPods pod. React Native's CLI finds a library's iOS code only through a *.podspec file, also in an app that
# uses Swift Package Manager, which builds ios/Package.swift and never reads this file. CocoaPods apps get this message.
raise "cyl-curl-networking-react-native supports Swift Package Manager only (React Native 0.87 or later): " \
      "run `npx react-native spm add --deintegrate`."
