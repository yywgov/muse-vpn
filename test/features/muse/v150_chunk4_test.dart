// 穿云 1.5.0 (batch 1, chunk 4): automatic backups before restore / update, Windows toast sender.
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/data/notify.dart';

void main() {

  group('#140 Windows toast sender', () {
    test('the installed app id when the Start-menu shortcut exists', () {
      final env = {'APPDATA': r'C:\Users\u\AppData\Roaming', 'ProgramData': r'C:\ProgramData'};
      expect(museWindowsToastAppId(env, (p) => p == r'C:\ProgramData\Microsoft\Windows\Start Menu\Programs\穿云.lnk'), museWindowsAppId);
      expect(museWindowsToastAppId(env, (p) => p.startsWith(r'C:\Users')), museWindowsAppId);
    });
    test('PowerShell (portable zip) otherwise', () {
      final id = museWindowsToastAppId(const {}, (_) => true);
      expect(id, contains('powershell.exe'));
      expect(museWindowsToastScript('a', 'b', appId: id), contains(r"'{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'"));
      expect(museWindowsToastScript('a', 'b', appId: museWindowsAppId), contains("'Chuanyun.App'"));
    });
  });
}
