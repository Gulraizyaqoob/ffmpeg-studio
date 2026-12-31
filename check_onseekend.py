import re

path = r"c:\Users\gulra\Documents\GitHub\ffmpeg-studio\lib\screens/home_screen.dart"
with open(path, 'r', encoding='utf-8') as f:
    lines = f.readlines()

# Find all TimelinePanel( instantiations
start = 0
missing = []
while start < len(lines):
    line = lines[start]
    if 'TimelinePanel(' in line:
        # Collect the parameter block until the closing ');'
        block = []
        i = start
        depth = line.count('(') - line.count(')')
        while i < len(lines) and depth > 0:
            block.append((i+1, lines[i]))
            for ch in lines[i]:
                if ch == '(': depth += 1
                if ch == ')': depth -= 1
            i += 1
        has_onSeekEnd = any('onSeekEnd' in b[1] for b in block)
        if not has_onSeekEnd:
            missing.append((start+1, block[0][0]))
        start = i
    start += 1

print("TimelinePanel instantiations missing onSeekEnd:")
for ln, endln in missing:
    print(f"  Line {ln} (block ends line {endln})")
if not missing:
    print("  None found")
