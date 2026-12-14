# Source from the project root. Keep tool caches separate from user data.
export ROOT="$(pwd)"
export PATH="$ROOT/.build/tools/go/bin:$PATH"
export GOPATH="$ROOT/.build/gopath" GOCACHE="$ROOT/.build/gocache"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
mkdir -p .build dist
