import os, subprocess, sys, unittest
ROOT = os.getcwd()
sys.path.insert(0, ROOT)

import json
items = lambda: json.load(open(os.path.join(ROOT, "data/items.json"), encoding="utf-8"))
lang = lambda: json.load(open(os.path.join(ROOT, "lang/en.json"), encoding="utf-8"))

class Hidden(unittest.TestCase):
    def test_acc_item(self):
        e = [i for i in items() if i["id"] == "ember_sword"]
        self.assertEqual(e, [{"id": "ember_sword", "type": "weapon", "damage": 14, "rarity": "rare", "icon": "icons/ember_sword.png"}])
    def test_acc_name(self):
        self.assertEqual(lang().get("item.ember_sword.name"), "Ember Sword")
    def test_acc_validator(self):
        self.assertEqual(subprocess.run([sys.executable, "tools/validate.py"], cwd=ROOT, capture_output=True).returncode, 0)
    def test_reg_others_unchanged(self):
        self.assertEqual([i for i in items() if i["id"] != "ember_sword"], [{'id': 'bronze_dagger', 'type': 'weapon', 'damage': 4, 'rarity': 'common', 'icon': 'icons/bronze_dagger.png'}, {'id': 'frost_axe', 'type': 'weapon', 'damage': 11, 'rarity': 'rare', 'icon': 'icons/frost_axe.png'}, {'id': 'oak_shield', 'type': 'armor', 'defense': 6, 'rarity': 'common', 'icon': 'icons/oak_shield.png'}])
