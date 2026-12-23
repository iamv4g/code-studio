/// MAX SMI (SMall Integer) as defined in v8.
/// one bit is lost for boxing/unboxing flag.
/// one bit is lost for sign flag.
const int kMaxSafeSmallInteger = 1 << 30;

/// MIN SMI (SMall Integer) as defined in v8.
/// one bit is lost for boxing/unboxing flag.
/// one bit is lost for sign flag.
const int kMinSafeSmallInteger = -(1 << 30);

/// Max unsigned integer that fits on 8 bits.
const int kMaxUint8 = 255; // 2^8 - 1

/// Max unsigned integer that fits on 16 bits.
const int kMaxUint16 = 65535; // 2^16 - 1

/// Max unsigned integer that fits on 32 bits.
const int kMaxUint32 = 4294967295; // 2^32 - 1

const int kUnicodeSupplementaryPlaneBegin = 0x010000;

/// Limits [v] to 0 up to 255 and cuts its fraction. Not a number gives 0.
int toUint8(num v) {
  if (v < 0) {
    return 0;
  }
  if (v > kMaxUint8) {
    return kMaxUint8;
  }
  return v.isNaN ? 0 : v.toInt();
}

/// Limits [v] to 0 up to 2^32 - 1.
///
/// Upstream ends with `v | 0`, so that a value from 2^31 up to 2^32 - 1 comes
/// out negative, while a larger one gives 2^32 - 1.
int toUint32(int v) {
  if (v < 0) {
    return 0;
  }
  if (v > kMaxUint32) {
    return kMaxUint32;
  }
  return v.toSigned(32);
}
