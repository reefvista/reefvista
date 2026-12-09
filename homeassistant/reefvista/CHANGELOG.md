# Changelog

## 2026.12.0-beta.6

- **Version with its beta stage** in the settings of the app, e.g. “2026.12.0 Beta 6”.
- **ICP analyses from ATI**: the report button leads to the analysis in your ATI account, also after you deleted the share link.
  On the first start the add-on copies the database, then moves the links of ATI analyses imported earlier.
- Release files are signed. For the add-on nothing changes: Home Assistant offers the update as before.

## 2026.12.0-beta.5

- **ICP analyses from the ATI lab**: import by share link or from ATI's CSV export, like those of Fauna Marin and Tropic Marin.
- **ICP analyses in the measurement list**: every imported analysis is a row of its own at its sampling date. Link it to your own
  measurement of the same sample, and the analysis shows your home tests beside the lab values with their deviation.
- **Update from an earlier version**: on the first start the add-on copies the database, then removes once the measurements that
  earlier versions created as mere copies of the lab values; measurements with values of your own stay and remain linked.
- Announces itself to the ReefVista integration, which then shows up as “Discovered” with the add-on's address.

## 2026.12.0-beta.4

- First version of the add-on: ReefVista inside Home Assistant through ingress, data in the add-on's own storage.
