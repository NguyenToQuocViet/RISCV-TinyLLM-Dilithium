/*-----------------------------------------------------------------------------
 * File        : sum.c
 * Description : Loop check, sum of 1..n against 55.
 * Author      : Viet Nguyen To Quoc
 * Date        : 2026-12-18
 *---------------------------------------------------------------------------*/

int n = 10;

int main(void) {
    int result = 0;

    for (int i = 0; i <= n; i++)
        result += i;

    if (result != 55)
        return 2;

    return 1;
}
