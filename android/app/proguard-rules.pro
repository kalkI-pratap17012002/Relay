# Protobuf-lite (generated message classes use reflection internally via GeneratedMessageLite's
# `dynamicMethod`, which switches on field-info metadata rather than calling setters/getters by
# name — so the runtime itself does not need every field/method individually kept. However the
# library still introspects the generated classes' shape (e.g. via the `newMessageInfo` path), so
# the blanket -keep below on relay.** (the protoc-kotlin-lite generated package) and the protobuf
# runtime package itself is required and sufficient; -keepclassmembers is intentionally broader
# than -keep alone since builder/message inner classes need their members preserved too.
-keep class com.google.protobuf.** { *; }
-keepclassmembers class com.google.protobuf.** { *; }
-keep class relay.** { *; }
-keepclassmembers class relay.** { *; }
-dontwarn com.google.protobuf.**

# Hilt / Dagger generated code (components, modules, factories, the
# Hilt_*/[Component]_Factory/[Module]_*Provide* classes are all reflectively looked up by name
# at app startup via the generated entry points).
-keep class dagger.hilt.** { *; }
-keep class dagger.internal.** { *; }
-keep class javax.inject.** { *; }
-keep class * extends dagger.hilt.android.internal.managers.ViewComponentManager
-keep @dagger.hilt.android.lifecycle.HiltViewModel class * { *; }
-keep class **_HiltModules { *; }
-keep class **_HiltComponents { *; }
-keep class **_Factory { *; }
-keep class **_MembersInjector { *; }
-keepclassmembers,allowobfuscation class * {
    @javax.inject.Inject <init>(...);
    @javax.inject.Inject <fields>;
}
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod

# Kotlin coroutines
-keepnames class kotlinx.coroutines.internal.MainDispatcherFactory {}
-keepnames class kotlinx.coroutines.CoroutineExceptionHandler {}
-keepclassmembernames class kotlinx.coroutines.flow.** { volatile <fields>; }
-dontwarn kotlinx.coroutines.flow.**

# WebRTC (io.getstream:stream-webrtc-android, package org.webrtc). The native (JNI) layer looks up
# fields/methods on these Java/Kotlin classes by name and signature (e.g. PeerConnection,
# VideoTrack, MediaStreamTrack, SessionDescription, the various *Observer callback interfaces), so
# anything in org.webrtc must be kept verbatim — R8 cannot see the JNI call sites to know these
# are used. This is the single most safety-critical rule in this file: dropping it produces a
# release build that compiles and installs fine but silently fails (UnsatisfiedLinkError /
# NoSuchMethodError from native code) the first time a peer connection or capturer touches it.
-keep class org.webrtc.** { *; }
-keepclassmembers class org.webrtc.** { *; }
-dontwarn org.webrtc.**

# AndroidX Keystore / java.security — these are framework/JDK classes, not app/library code that
# R8 strips, so no -keep is required. KeyManager (core/security) uses standard
# java.security.KeyPairGenerator/KeyStore/Signature APIs and android.security.keystore.* classes,
# none of which are shrunk since they come from the Android SDK, not app/library jars.

# SpeechRecognizer (android.speech.SpeechRecognizer) is a system API accessed via bindService to
# the device's speech-recognition service — no app-side reflection, so no rule is needed.

# Jetpack Compose: AGP 8.7.3 + the Compose compiler/runtime artifacts (compose-bom 2025.05.01)
# ship consumer ProGuard rules bundled in their AARs (see e.g.
# androidx.compose.runtime:runtime's META-INF/proguard/*.pro), which R8 automatically merges in —
# no additional Compose-specific keep rules are added here to avoid duplicating what the
# dependencies already declare.
