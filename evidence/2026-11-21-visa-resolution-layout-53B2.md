# Visa App session resolution controls

Base revision: `d4bc0ebbd`.

The Rails controller suite passed 5 tests and 23 assertions. Using its rendered HTML in Chromium
with JavaScript disabled, at 390, 768 and 1440 pixels, radio selection replaced the earlier
selection when one session was required. The checkbox variant retained both selections when two were
required. The primary submit was above Cancel, and Cancel opened the native confirmation popover at
each width. Browser checks used fixture markup and submitted no session termination.
