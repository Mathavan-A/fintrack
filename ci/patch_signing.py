"""Make the generated Flutter Android project sign release builds with our own key."""
import glob, os, re, sys

app_dir = sys.argv[1]
files = glob.glob(os.path.join(app_dir, 'build.gradle.kts')) + glob.glob(os.path.join(app_dir, 'build.gradle'))
if not files:
    sys.exit('no app build.gradle found')
path = files[0]
src = open(path).read()
kts = path.endswith('.kts')

if kts:
    block = '''    signingConfigs {
        create("release") {
            storeFile = file(System.getenv("KS_PATH"))
            storePassword = System.getenv("KS_PASS")
            keyAlias = "fintrack"
            keyPassword = System.getenv("KS_PASS")
        }
    }

'''
    new = src.replace('signingConfig = signingConfigs.getByName("debug")',
                      'signingConfig = signingConfigs.getByName("release")')
else:
    block = '''    signingConfigs {
        release {
            storeFile file(System.getenv("KS_PATH"))
            storePassword System.getenv("KS_PASS")
            keyAlias "fintrack"
            keyPassword System.getenv("KS_PASS")
        }
    }

'''
    new = src.replace('signingConfig signingConfigs.debug', 'signingConfig signingConfigs.release')

if new == src:
    sys.exit('release signingConfig line not found in ' + path)
m = re.search(r'^\s*buildTypes\s*\{', new, re.M)
if not m:
    sys.exit('buildTypes block not found')
new = new[:m.start()] + block + new[m.start():]
open(path, 'w').write(new)
print('patched', path)
