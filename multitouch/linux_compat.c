#include <errno.h>
#include <stdio.h>
#include <stdlib.h>

int hxt_local_init_get_control_socket(const char *name)
{
    char env_name[128];
    char *value, *end;
    long fd;

    if (!name || !*name) {
        errno = EINVAL;
        return -1;
    }
    snprintf(env_name, sizeof(env_name), "ANDROID_SOCKET_%s", name);
    value = getenv(env_name);
    if (!value || !*value) {
        errno = ENOENT;
        return -1;
    }
    errno = 0;
    fd = strtol(value, &end, 10);
    if (errno || *end || fd < 0) {
        errno = EINVAL;
        return -1;
    }
    return (int)fd;
}
