#include "IntegrityAnchor.h"

#define NOVAX_HASH_PREFIX "NOVAX_HASH_MARKER:"

__attribute__((used, visibility("hidden")))
static const char kNovaXIntegrityAnchor[] =
    NOVAX_HASH_PREFIX
    "0000000000000000000000000000000000000000000000000000000000000000";

const char *NovaXExpectedTextHash(void) {
    return kNovaXIntegrityAnchor + (sizeof(NOVAX_HASH_PREFIX) - 1);
}
