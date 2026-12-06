# VINTF

`manifest.xml` is generated from the stock OP5911 vendor/odm manifests.
`target-level` is raised from 6 to 7 so Android 17 can match it against
`compatibility_matrix.7.xml`. `ofono`/ODM fragments are merged into the
single manifest here; do not also install the stock `etc/vintf` trees.

`device_framework_matrix.xml` lists every stock HAL as optional. Validate
the result with `checkvintf` and remove `optional` from HALs you actually
need to enforce.
