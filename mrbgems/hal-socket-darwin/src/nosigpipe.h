#include <sys/socket.h>

int picorb_darwin_connect(int fd, const struct sockaddr *addr, socklen_t len);
int picorb_darwin_accept(int fd, struct sockaddr *addr, socklen_t *len);
#define connect(fd, addr, len) picorb_darwin_connect(fd, addr, len)
#define accept(fd, addr, len) picorb_darwin_accept(fd, addr, len)
