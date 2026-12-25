# Fireworks AI

Connect Fireworks AI in OpenCode on this Mac, then enable Fireworks AI in OpenQuota
if it isn't already enabled. Balance is always visible and starts unpinned.

OpenQuota reads the active Fireworks key from OpenCode's local database on each
refresh. It requests the first account's USD billing summary from account creation
through the next UTC midnight. The estimate subtracts lifetime spending from
prepaid funding and stops at zero. Billing delays can affect the result.

The default funding assumption is **$6**, matching the Credits widget. Fireworks
doesn't report deposits in this summary. After a top-up, set total lifetime funding
in dollars, including the original credit. For example, for $12 total, run
`defaults write com.hxutixnnn.openquota fireworksFundedUSD -float 12`.
The widget has its own funding setting. Check the Fireworks dashboard for the
actual balance, especially if you have multiple accounts, grants or refunds.
