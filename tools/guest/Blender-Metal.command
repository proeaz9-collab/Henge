#!/bin/bash
# Blender 3.6 on the GPU, as an experiment: makes a copy of the app that is told the GPU's argument
# buffers are tier 2 (see blender-metal/tier2.c) and opens it with Metal. The original is not changed.
# Run in the guest: bash Blender-Metal.command (add --debug-gpu for a detailed, slower log)   Remove: delete "Blender36-Metal.app" in your
# Applications folder. Made by blender-metal/build.sh; needs no developer tools.
set -u
src=${BLENDER_APP:-}
if [ -z "$src" ]; then
    for app in /Applications/Blender36.app "/Applications/Blender 3.6.app" /Applications/Blender.app "$HOME/Applications/Blender36.app"; do
        [ "$(defaults read "$app/Contents/Info" CFBundleShortVersionString 2>/dev/null | cut -c1-3)" = 3.6 ] && src=$app && break
    done
fi
[ -d "$src" ] || { echo "Не знайшов Blender 3.6 у Програмах."; exit 1; }
dst="$HOME/Applications/Blender36-Metal.app"
log="$HOME/Desktop/Blender-Metal.txt"
lib="$dst/Contents/Resources/henge-tier2.dylib"
ready="$HOME/Applications/.Blender36-Metal.ready"
sum=$(shasum -a 256 "$0" | cut -c1-64)
if [ ! -x "$dst/Contents/MacOS/Blender" ] || [ "$(cat "$ready" 2>/dev/null)" != "$sum" ]; then
    echo "Роблю копію $src (це може тривати кілька хвилин)..."
    mkdir -p "$HOME/Applications"
    rm -rf "$dst" "$ready"
    cp -cR "$src" "$dst" 2>/dev/null || { rm -rf "$dst"; cp -R "$src" "$dst"; } || { echo "Не вдалося скопіювати: перевірте вільне місце."; exit 1; }
    xattr -cr "$dst" 2>/dev/null
    sed -n '/^__TIER2__$/,$p' "$0" | sed 1d | base64 -D | gunzip > "$lib"
    [ -s "$lib" ] || { echo "Файл скрипта пошкоджений: завантажте його ще раз."; exit 1; }
    # Blender's own signature makes dyld ignore the library; a local one does not.
    codesign --force --sign - "$lib" && codesign --force --sign - "$dst" || { echo "Не вдалося підписати копію."; exit 1; }
    echo "$sum" > "$ready"
fi
crash="${TMPDIR:-/tmp}/blender.crash.txt"
rm -f "$crash"
echo "Запускаю Blender на відеочипі. Перший запуск може бути довгим."
{ sw_vers; sysctl -n hw.model; } > "$log" 2>&1
DYLD_INSERT_LIBRARIES="$lib" "$dst/Contents/MacOS/Blender" --gpu-backend metal "$@" 2>&1 | tee -a "$log"
code=${PIPESTATUS[0]}
{ echo "exit $code"; [ -f "$crash" ] && cat "$crash"; } >> "$log"
echo "Blender закрився (код $code). Звіт: $log"
exit "$code"
__TIER2__
H4sIAAAAAAACA+2dXUxcxxXH594FDBjjdSB4Gyf2ArFNq5QPJ43y4TYLrFPTEIOBJtRqM95lZ9lN
lrvbe++CqZV2GyVt89CIVdIkVRMr/XgoyK4iiz40UlVkt1IfkvQrdSxVISSKWquyJSu2KbabuOfe
O3e5u4DVl1aq+v9Jw5z/mZkzZ+YegTQP9u+unPu4hjGFERXU/NQWyhl7yrYY+wS1FpUxzof2DA+x
FbRsWV2Xy1Yh/Zyb4pC5PG9FvAan260ua9UbuIzlvJJzw8xGjTXj7Q44/V6P9sarlPFqiuLxhEhl
hL5KvCdlvIMeff38RgxTT2qja+T3gYw3pRRrF7XknjnPahNJLcaTWjy9SjzzJqfv92iVrQ3nIsHj
emRMrJ7fb28qPq+lfZ716xlLeONZdXLGjhPuHOrk3X37Bp1oIWc86E4s0T7ZVFl7nI+mzaI8V48X
8MTz5lXhqTln/VjaurSkyeNZbWRFvICMVynnB0riVZXcW/E5PQPy69+1hvae08krFeHG5Fg0neIZ
U18zXrtHe/NaV5Ib57GIGSm9t2Xdnis+Z3tJPLbKOffacXp79j2wJ9zj1sZc8Xd09d4yp1dkc2mi
zNvlPGvvyjnnTkJyndUPU/+i9O+QdfB7Of7JEq3Kb2/peqveTzB2xanHQu1XyaZKf9V1zumn9RtX
8dfKGrV+P7RlDb0tlYy2xSZTMTm+QX7bQOGbOicP6ZmImWhLCG1UfNpMCn1XK61KRt24n5Lncdkl
91EKUbfYdrkc3yL3OH4lc+GtzB3xo99nb97bNxmqWbF/X7kVpZArtcFJwxRjrV3eDG6R+/efZGyJ
AQAAAAAAAAAA4P+Ba93KH5a4Mr34sDp9sc83/dHhsmlyT7Gp5vwLjD1Xydj5yqrQZaaELiss98cm
lhvwUf9dGrPnnWnON5LvcdIXfGzG9h291fYdIl9dFZu9SP65Sjar0Fjj1Pb8gq9uxqSxRfLbvrId
5KufScsYti/s+B4l3z9c33ccnyDfJdd32vEdJN/zFWzWoPYwtc9UOPsulLPZOfW+UznSi25+/S35
BfJZcRd8DTPv+TbP5EgvkQ4q7OeW7yBpleZ2vbot76N+5GhL3pr3CvntOykPXa6jO7lxHct7Y1SW
sfylZjZt5/Z6i33W3ZTbR4fDdL/ddM9d00u8c5ruPT/n44VYPopl5+bfTvvkBmoZq18xVrMz31mR
G1i32tjpnfkf0jrr+6y211ZaE6Qxa08/zfe/35hn6jbHPu6xPwwu200e/4DHfsKx2ykHv0r7u3aF
x6722LUe+waP3eDYHWR3nGD585//1bTfE7OfscDla9c2W3Vq2Yse+4LHPu+xz3nsv0s7/KXeMO/Z
N7hnYIj39nQNdA707Blkbc7zWFtvMqpH9Mm2+63H8Im0/pjR9qAwI6nWuOtwdNHTWjr66Ehrp3xY
8zz23RO05waTRlBLm8GE0EU1e3Cot1sXEVM4O4ZFPJJNmWExnhwRjCKJEZOPCrM7FTEMZogU18Vo
kmbq+6zn+RHLTa5MKjIiKHoiHbMWjfAxY3RQaLHi7c2ECOpZzUyOCTeJiUSEfkSMoDiUoa1ErLp4
iZaWScfsjKpZRB/NjgnN7MrG40I3BrOZTFo32f6OO0Pt99y1cr+YnhwXetCITBpByx3cnsreFuxK
UXIkKAsznYoVRqrt982b5e8fb2+/YzYwdgdz2sXNzphlW2/V9TSjhlq95yn9rOI8nbpvqsrXBphy
aKvir9lmv19b76M3X71mc9Z9mA7X9vcfUV5Wn/U9V/a98ucrXlj3YmW1L6HUsvl3/vTWn0+9fTq8
Xk0sK/yZAAAAAAAAAAAAAAAAAAAAAAAAAAAAAPwv0YArAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAA/lu8JP8j9Z/Kflb2c7J/XfanA7grAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAADgP8WmxsD+JvYQ+yoLxSZTMW6Y2SiPJrWY0Nn+TVMhzslFQs94ZDpr
2pLW6yzEY6l0RmiMtF5pKWNyzBb+EI9n9KRmxm0ZIDmhJ01hq2CIG8Icj2adwZYQz2rkENo4swMr
nLMKpo4lOOWVjPKEiFg57eAxI80TES2WEuy2MvZqTmXOTweFWi39uLjZ0TdIzeS/X9AkdY3UHVIH
pL5P6lul7pO6XepH3HgNjk5JfVbud87S1TQ/5+g3qG306HdLtOHkrLjf43CJfqJEP1uij5To6RJ9
vES/VqJPluj11Gqo+a3akPdXR22DdS4r9+vMsSl8Rs7NRFZ7jLmfuaCdcvFIqpeCkgWzrO2KKciI
ZkwInZtJoe9ibifrT1beijL2lLCnfAul6RZloRyXC5Hz0vKjAJ76s7eiMOMRWu9wZb5mjroltnyn
9eSzyvMDppYxpjLLjlEbluPkPNkfVO3r/TfY0uJa9vFb7fzYgWM/rnvqWz86k/1689W/PLDtofZf
f2ie6nj79sW7f3n7/LczQ6OvvfFK4mepih9M3H1155HFr0S//IVNn/vFS6GpezfGuz974s73/Ky1
5diu97+x+9L6N+e3H/O/+3ROOfBNff6Whdq/3nj+6fpM7cuNP9nQuDX2z9SBj+sfOf7O335TN7zj
cfFMePiLzVruXzcWzrZIxAAA
