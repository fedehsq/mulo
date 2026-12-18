#include "AmuleLanResolver.h"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <resolv.h>
#include <string.h>

int amule_lan_dns_servers_ipv4(char out[][16], int max) {
    struct __res_state state;
    memset(&state, 0, sizeof state);
    if (res_ninit(&state) != 0) return -1;
    union res_sockaddr_union servers[MAXNS];
    int total = res_getservers(&state, servers, MAXNS);
    int found = 0;
    for (int i = 0; i < total && found < max; i++) {
        if (servers[i].sin.sin_family != AF_INET) continue;
        if (inet_ntop(AF_INET, &servers[i].sin.sin_addr, out[found], 16) != NULL) found++;
    }
    res_ndestroy(&state);
    return found;
}
