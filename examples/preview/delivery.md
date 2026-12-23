Feature: Delivery options
  Scenario: Check the cost of store pickup
    Given I see the "Delivery options" heading
    When I open "Store pickup"
    Then I see "Pickup is free at the Market Street store."
    When I choose DONE
