/*
 * The half of quirc that finds QR codes in a picture, as one file. ../lib/quirc has its files as they
 * are; what is set for them is set here.
 */

/* An ESP32-S3 computes with float only, and the same everywhere gives the same everywhere. */
#define QUIRC_FLOAT_TYPE float
#define QUIRC_USE_TGMATH

/* A build may define QUIRC_MAX_REGIONS: how many shapes a picture may have, 254 unless it does. */

/* A picture must not be able to stop the program. */
#ifndef NDEBUG
#define NDEBUG
#endif

#include "../lib/quirc/quirc.c"
#include "../lib/quirc/version_db.c"
#include "../lib/quirc/identify.c"
