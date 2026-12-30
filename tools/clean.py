# Takes the names of folders on the Mac it was built on out of the app: python3 tools/clean.py program folder
import re, sys
d = open(sys.argv[1], 'rb').read()
d = re.sub(re.escape(sys.argv[2].encode()) + rb'[^\x00]*', lambda m: b'x' * len(m.group()), d)
open(sys.argv[1], 'wb').write(d)
