// Every condition of cyl_resend.h, without a network: a POST sent twice is worse than one that fails.
// Built and run by host-check.sh, which also checks that both bridges have the same header.
#include <stdio.h>

#include "cyl_resend.h"

static int failures = 0;

static void check(const char *name, int got, int want) {
    if (got != want) {
        printf("FAIL %s: %d, expected %d\n", name, got, want);
        failures++;
    }
}

int main(void) {
    const long long body = 4000000;
    const long long limit = CYL_UPLOAD_BUFFER_BYTES;
    //                                 send_error, new, redirects, answered, sent, body, canceled
    check("a cut upload", cyl_may_send_again(1, 0, 0, 0, 100000, body, 0), 1);
    check("nothing sent yet", cyl_may_send_again(1, 0, 0, 0, 0, body, 0), 1);
    check("another error", cyl_may_send_again(0, 0, 0, 0, 100000, body, 0), 0);
    check("a new connection", cyl_may_send_again(1, 1, 0, 0, 100000, body, 0), 0);
    check("after a redirect", cyl_may_send_again(1, 0, 1, 0, 100000, body, 0), 0);
    check("an answer byte", cyl_may_send_again(1, 0, 0, 1, 100000, body, 0), 0);
    check("canceled", cyl_may_send_again(1, 0, 0, 0, 100000, body, 1), 0);
    check("the whole body counted", cyl_may_send_again(1, 0, 0, 0, body, body, 0), 0);
    check("only the last send uncounted", cyl_may_send_again(1, 0, 0, 0, body - limit, body, 0), 0);
    check("one byte more than a send", cyl_may_send_again(1, 0, 0, 0, body - limit - 1, body, 0), 1);
    check("a body that fits one send", cyl_may_send_again(1, 0, 0, 0, 0, limit, 0), 0);
    check("no body", cyl_may_send_again(1, 0, 0, 0, 0, 0, 0), 0);
    printf("resend rule: %d failures\n", failures);
    return failures != 0;
}
