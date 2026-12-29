#ifndef AEGIS_REACTION_H //Chong include 2 lan
#define AEGIS_REACTION_H

#define REACTION_COUNT_MAXIMUM 1000 //So lan do nhieu nhat trong 1 lenh

int reaction_measure(unsigned int count); //Tao loi count lan bang mach so sanh nguong, tra ve -1 neu mach khong bao loi
unsigned int reaction_get_nanoseconds(unsigned int index); //Thoi gian phan ung cua CPU o lan do thu index

#endif
