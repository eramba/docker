#!/bin/bash
# Quote the account name, so a DB_USERNAME with a hyphen or another special
# character (for example "my-user") is granted instead of ending the statement.
user=${MYSQL_USER//\\/\\\\}
user=${user//\'/\'\'}
mysql -u root -p"$MYSQL_ROOT_PASSWORD" -e "GRANT PROCESS ON *.* TO '${user}'@'%';"
