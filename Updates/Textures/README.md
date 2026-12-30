# Add a texture without AI

This public folder is for .szs files you made or have permission to publish. Anything uploaded here can be downloaded by everyone. Keep the original pack and local backups outside this folder.

1. Find the exact game filename in [the base index](../../Assets/Bundle.csv). A texture with the same name replaces that slot. For a new slot, check the exact filename the game loads first. This tool cannot create new game slots.
2. On GitHub, choose **Add file > Upload files** in this folder. Upload your finished .szs with its exact capitalization, using letters, numbers, underscores and hyphens in the filename. A renamed PNG is not an SZS archive.
3. Keep earlier additions here so users can skip versions. To revise one, replace it under the same name. The builder regenerates the packaged texture index, including byte counts and SHA-256. Leave the base CSV alone.
4. Record the creator and permissions in [credits.md](../../credits.md) and describe the change in [CHANGELOG.md](../../CHANGELOG.md).
5. Test the build on a spare copy of the pack before publishing. See [the publishing guide](../../README.md#publish-an-update).

The small update channel handles filename-based textures and models. Dedicated HUD layouts, menus, courses, music and language archives have their own compatibility and routing rules. A new component or a change to the original base bundle needs a reviewed installer or base-pack change.
