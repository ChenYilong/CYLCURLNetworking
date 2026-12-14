#!/bin/bash
# Type-checks and packages the HarmonyOS HAR in a throwaway DevEco project.
# Usage: scripts/verify-harmonyos/run.sh   (needs DevEco Studio; DEVECO overrides its Contents folder)
set -euo pipefail
deveco=${DEVECO:-/Applications/DevEco-Studio.app/Contents}
export DEVECO_SDK_HOME="$deveco/sdk" JAVA_HOME="$deveco/jbr/Contents/Home"
export PATH="$deveco/tools/node/bin:$JAVA_HOME/bin:$PATH"
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d /tmp/cylverify.XXXXXX)
mkdir -p "$work/hvigor" "$work/AppScope/resources/base/element" "$work/AppScope/resources/base/media"
rsync -a --exclude '._*' "$here/../../packages/harmonyos/cyl_cronet" "$work/"
cd "$work"
cat > build-profile.json5 <<'JSON'
{ "app": { "signingConfigs": [], "products": [ { "name": "default", "compatibleSdkVersion": "5.1.0(18)",
      "targetSdkVersion": "6.0.1(21)", "runtimeOS": "HarmonyOS" } ], "buildModeSet": [ { "name": "debug" } ] },
  "modules": [ { "name": "cyl_cronet", "srcPath": "./cyl_cronet" } ] }
JSON
echo "import { appTasks } from '@ohos/hvigor-ohos-plugin'; export default { system: appTasks, plugins: [] };" > hvigorfile.ts
echo "import { harTasks } from '@ohos/hvigor-ohos-plugin'; export default { system: harTasks, plugins: [] };" > cyl_cronet/hvigorfile.ts
echo '{ "apiType": "stageMode", "buildOption": {}, "targets": [ { "name": "default" } ] }' > cyl_cronet/build-profile.json5
echo '{ "modelVersion": "5.0.0", "dependencies": {} }' > oh-package.json5
echo '{ "modelVersion": "5.0.0", "dependencies": {} }' > hvigor/hvigor-config.json5
echo '{ "app": { "bundleName": "com.chenyilong.cylverify", "versionCode": 1, "versionName": "1.0.0", "label": "$string:app_name", "icon": "$media:icon" } }' > AppScope/app.json5
echo '{ "string": [ { "name": "app_name", "value": "verify" } ] }' > AppScope/resources/base/element/string.json
printf '\x89PNG\r\n\x1a\n' > AppScope/resources/base/media/icon.png
"$deveco/tools/hvigor/bin/hvigorw" --no-daemon --mode module -p module=cyl_cronet@default -p product=default assembleHar
find cyl_cronet/build -name '*.har'
echo "work folder: $work"
