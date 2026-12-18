/*-----------------------------------------------------------------------------
 * File        : main.c
 * Description : Multiply check, a * b through __mulsi3 (libgcc).
 * Author      : Viet Nguyen To Quoc
 * Date        : 2026-12-18
 *---------------------------------------------------------------------------*/

int a = 6;
int b = 7;

int main(void) {
    return (a * b == 42) ? 1 : 2;
}
