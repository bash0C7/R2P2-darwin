#include <unistd.h>
#include <uuid/uuid.h>
#include <time.h>

int picorb_darwin_gethostuuid(uuid_t id, const struct timespec *wait);
#define gethostuuid picorb_darwin_gethostuuid
