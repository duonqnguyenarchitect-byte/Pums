#!/bin/zsh
# Đóng gói, ký và tải Pums lên TestFlight.
#   testflight.sh        bản thử nội bộ, nhận mã tặng
#   testflight.sh icloud bản thử nội bộ có đồng bộ iCloud (lược đồ CloudKit phải lên Production trước)
#   testflight.sh link   bản mời bằng link, không nhận mã tặng (Apple duyệt bản này, điều 3.1.1)
# Cần Local.xcconfig (mã app, Team ID) và Apple ID đã đăng nhập trong Xcode.
cd "${0:A:h}/.." || exit 1
TEAM=$(sed -n 's/^DEVELOPMENT_TEAM *= *//p' Local.xcconfig 2>/dev/null)
APP=$(sed -n 's/^PUMS_BUNDLE_ID *= *//p' Local.xcconfig 2>/dev/null)
if [[ -z "$TEAM" || -z "$APP" ]]; then echo "Thiếu PUMS_BUNDLE_ID hoặc DEVELOPMENT_TEAM trong Local.xcconfig"; exit 1; fi

CLOUD=()
case "$1" in
  "") CODES=YES; NOIBO=true ;;
  icloud) CODES=YES; NOIBO=true; CLOUD=(PUMS_CLOUD=YES) ;;
  link) CODES=NO; NOIBO=false ;;
  *) echo "Không hiểu \"$1\". Dùng: testflight.sh, testflight.sh icloud hoặc testflight.sh link"; exit 1 ;;
esac

# Tên trên App Store Connect là "1.1 (2)". Số phiên bản lấy từ project.yml, số build tăng dần từ 1 và chỉ tính lần đã tải lên.
VER=$(sed -n 's/^ *MARKETING_VERSION: *"\(.*\)"/\1/p' project.yml)
if [[ -z "$VER" ]]; then echo "Không thấy MARKETING_VERSION trong project.yml"; exit 1; fi
BUILD=1
while grep -qs "EXPORT SUCCEEDED" ".testflight/$VER-$BUILD/tai-len.log"; do BUILD=$((BUILD + 1)); done
OUT=.testflight/$VER-$BUILD
mkdir -p "$OUT"

fail() { echo "\n❌ $1\n"; grep -hE 'error:|error ' "$2" | sort -u | tail -12; echo "\nNhật ký đầy đủ: $PWD/$2"; exit 1; }

echo "1/2  Đóng gói và ký $APP, bản $VER ($BUILD). Mất vài phút..."
xcodebuild archive -project Pums.xcodeproj -scheme Pums -destination 'generic/platform=iOS' \
  -archivePath "$OUT/Pums.xcarchive" -allowProvisioningUpdates CURRENT_PROJECT_VERSION="$BUILD" PUMS_GIFT_CODES=$CODES $CLOUD \
  > "$OUT/dong-goi.log" 2>&1 || fail "Chưa đóng gói được." "$OUT/dong-goi.log"
echo "     Xong."

echo "\nNếu chưa có app Pums trên App Store Connect, tạo ngay bây giờ:"
echo "  appstoreconnect.apple.com > Apps > + > New App > iOS, tên Pums, Bundle ID $APP, SKU pums"
read "?Có rồi thì nhấn Enter để tải lên... "

cat > "$OUT/tuy-chon.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>signingStyle</key><string>automatic</string>
<key>teamID</key><string>$TEAM</string>
<key>manageAppVersionAndBuildNumber</key><false/>
<key>testFlightInternalTestingOnly</key><$NOIBO/>
</dict></plist>
PLIST
echo "2/2  Tải lên Apple..."
xcodebuild -exportArchive -archivePath "$OUT/Pums.xcarchive" -exportPath "$OUT/xuat" \
  -exportOptionsPlist "$OUT/tuy-chon.plist" -allowProvisioningUpdates \
  > "$OUT/tai-len.log" 2>&1 || fail "Chưa tải lên được." "$OUT/tai-len.log"
echo "\n✅ Đã tải lên. Apple cần xử lý một lúc rồi bản $VER ($BUILD) sẽ hiện trong mục TestFlight."
