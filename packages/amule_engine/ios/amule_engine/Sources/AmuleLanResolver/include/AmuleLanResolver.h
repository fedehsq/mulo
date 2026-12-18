// The resolver's DNS servers, for the home sharing network id
// (docs/plans/ios.md, section 6): libresolv's `res_getservers`, which Swift
// cannot reach (its state struct is not imported). C, and nothing else here.
#ifndef AMULE_LAN_RESOLVER_H
#define AMULE_LAN_RESOLVER_H

// Writes up to `max` IPv4 servers, dotted, into `out` (16 bytes each).
// Returns how many, or -1 if the resolver's configuration cannot be read.
int amule_lan_dns_servers_ipv4(char out[][16], int max);

#endif
