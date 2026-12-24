// [EN] For host-check.sh on Linux, with LD_PRELOAD: the lookup of hang.cyl.test takes 12 s and then fails; every other
// name goes to the C library. Writes "enter" and "return" to the file CYL_SLOW_DNS_LOG around each such lookup.
// [CN] 供 Linux 上的 host-check.sh 以 LD_PRELOAD 使用：hang.cyl.test 的解析耗时 12 秒后失败，其余名称交给 C 库。
// 每次这样的解析前后向 CYL_SLOW_DNS_LOG 指定的文件写入 "enter" 和 "return"。
#define _GNU_SOURCE
#include <dlfcn.h>
#include <netdb.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static void mark(const char *word) {
    const char *path = getenv("CYL_SLOW_DNS_LOG");
    FILE *log = path != NULL ? fopen(path, "a") : NULL;
    if (log == NULL) return;
    fprintf(log, "%s\n", word);
    fclose(log);
}

int getaddrinfo(const char *node, const char *service, const struct addrinfo *hints, struct addrinfo **res) {
    if (node != NULL && strcmp(node, "hang.cyl.test") == 0) {
        mark("enter");
        sleep(12);
        mark("return");
        return EAI_AGAIN;
    }
    int (*next)(const char *, const char *, const struct addrinfo *, struct addrinfo **) =
        (int (*)(const char *, const char *, const struct addrinfo *, struct addrinfo **)) dlsym(RTLD_NEXT, "getaddrinfo");
    return next != NULL ? next(node, service, hints, res) : EAI_FAIL;
}
