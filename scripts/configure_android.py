import os
import re
import glob

def remove_duplicate_main_activities():
    kotlin_root = "android/app/src/main"
    keep = os.path.normpath("android/app/src/main/kotlin/com/tjkamrul/call_bubble_recorder/MainActivity.kt")
    for pattern in ["**/MainActivity.kt", "**/MainActivity.java"]:
        for path in glob.glob(os.path.join(kotlin_root, pattern), recursive=True):
            if os.path.normpath(path) != keep:
                print(f"Removing stray generated file: {path}")
                os.remove(path)

def patch_gradle_kts(path):
    with open(path, "r", encoding="utf-8") as f:
        text = f.read()

    # Ensure minSdk = 24
    text = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 24", text)
    text = re.sub(r"minSdk\s*=\s*\d+", "minSdk = 24", text)

    # Ensure applicationId
    text = re.sub(
        r'applicationId\s*=\s*"[^"]+"',
        'applicationId = "com.tjkamrul.call_bubble_recorder"',
        text,
    )

    has_keystore = os.path.exists("android/key.properties") and os.path.exists("android/app/upload-keystore.jks")
    if has_keystore and "key.properties" not in text:
        imports_header = (
            "import java.util.Properties\n"
            "import java.io.FileInputStream\n\n"
        )
        props_loader = (
            "val keystoreProperties = Properties()\n"
            "val keystorePropertiesFile = rootProject.file(\"key.properties\")\n"
            "if (keystorePropertiesFile.exists()) {\n"
            "    keystoreProperties.load(FileInputStream(keystorePropertiesFile))\n"
            "}\n\n"
            "android {"
        )
        text = imports_header + text
        text = text.replace("android {", props_loader, 1)

        signing_block = '''
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties.getProperty("keyAlias")
            keyPassword = keystoreProperties.getProperty("keyPassword")
            storeFile = file(keystoreProperties.getProperty("storeFile"))
            storePassword = keystoreProperties.getProperty("storePassword")
        }
    }

    buildTypes {'''
        text = text.replace("buildTypes {", signing_block, 1)
        text = re.sub(
            r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
            'signingConfig = signingConfigs.getByName("release")',
            text,
        )
        print("Configured Kotlin DSL Gradle with permanent release keystore!")
    else:
        print("No release keystore secrets found; using default signing.")

    with open(path, "w", encoding="utf-8") as f:
        f.write(text)

def patch_gradle_groovy(path):
    with open(path, "r", encoding="utf-8") as f:
        text = f.read()

    text = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 24", text)
    text = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 24", text)
    text = re.sub(
        r'applicationId\s*=\s*"[^"]+"',
        'applicationId = "com.tjkamrul.call_bubble_recorder"',
        text,
    )
    text = re.sub(
        r'applicationId\s+"[^"]+"',
        'applicationId "com.tjkamrul.call_bubble_recorder"',
        text,
    )

    has_keystore = os.path.exists("android/key.properties") and os.path.exists("android/app/upload-keystore.jks")
    if has_keystore and "key.properties" not in text:
        props_loader = (
            "def keystoreProperties = new Properties()\n"
            "def keystorePropertiesFile = rootProject.file('key.properties')\n"
            "if (keystorePropertiesFile.exists()) {\n"
            "    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))\n"
            "}\n\n"
            "android {"
        )
        text = text.replace("android {", props_loader, 1)
        signing_block = '''
    signingConfigs {
        release {
            keyAlias keystoreProperties['keyAlias']
            keyPassword keystoreProperties['keyPassword']
            storeFile file(keystoreProperties['storeFile'])
            storePassword keystoreProperties['storePassword']
        }
    }

    buildTypes {'''
        text = text.replace("buildTypes {", signing_block, 1)
        text = text.replace("signingConfig = signingConfigs.debug", "signingConfig = signingConfigs.release")
        text = text.replace("signingConfig signingConfigs.debug", "signingConfig signingConfigs.release")
        print("Configured Groovy Gradle with permanent release keystore!")

    with open(path, "w", encoding="utf-8") as f:
        f.write(text)

if __name__ == "__main__":
    remove_duplicate_main_activities()
    kts = "android/app/build.gradle.kts"
    groovy = "android/app/build.gradle"
    if os.path.exists(kts):
        patch_gradle_kts(kts)
    elif os.path.exists(groovy):
        patch_gradle_groovy(groovy)
    else:
        raise FileNotFoundError("Neither build.gradle.kts nor build.gradle found!")
