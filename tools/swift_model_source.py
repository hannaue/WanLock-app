"""Load the real Codable models without iOS-only disk and monitoring APIs."""
def model_source(root, frameworks_stub=None):
    source = (root / 'Tsumilog/Shared.swift').read_text()
    # Supporting types live after StudyDisk; truncating at StudyDisk omitted them.
    models = source.split('enum StudyDisk', 1)[0]
    models += 'struct StudyTag' + source.split('struct StudyTag', 1)[1].split('extension StudyDisk', 1)[0]
    models += 'enum Quotes' + source.split('enum Quotes', 1)[1]
    models = '\n'.join(line for line in models.splitlines() if not line.startswith('import '))
    stub = frameworks_stub or 'import Foundation\nstruct FamilyActivitySelection: Codable {}\nstruct ApplicationToken: Codable {}\n'
    return stub + models + '\n'
