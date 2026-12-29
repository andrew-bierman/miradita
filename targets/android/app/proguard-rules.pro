# Keep kotlinx.serialization serializers
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.SerializationKt
-keep,includedescriptorclasses class com.miradita.companion.contract.**$$serializer { *; }
-keepclassmembers class com.miradita.companion.contract.** {
    *** Companion;
}
