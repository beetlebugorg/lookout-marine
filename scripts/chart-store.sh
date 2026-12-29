# The store that the packages of Lookout get their charts from. Each script that builds a
# package reads this file and gives `$store` to the build of the core.
#
# An app keeps this address and this key for good. A change of them reaches only the
# people who get a newer app, and the old address must go on for the others.
#
# The key is public: it only checks the list. Its secret half is in no computer of a build.
store="-Dchart-store=https://charts.beetlebug.org -Dchart-store-root=53c9aba829116614c0dc05c9fafd115cb1ebad1efd2192caf558e8a500def010"
