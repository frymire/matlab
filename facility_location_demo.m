function result = facility_location_demo(showPlot)
%FACILITY_LOCATION_DEMO Standalone single-source capacitated facility location.
%   RESULT = FACILITY_LOCATION_DEMO opens facilities and assigns every customer
%   to exactly one open facility, minimizing fixed opening plus shipping costs.
%   FACILITY_LOCATION_DEMO(false) runs without creating a figure.
%
%   Requires MATLAB and Optimization Toolbox (intlinprog). No external functions,
%   data files, random sampling, or other toolboxes are used.
%
%   From this file's folder:
%       result = facility_location_demo;
%
%   Model (i = facility, j = customer):
%       y(i) = 1 if facility i opens; x(i,j) = 1 if i serves customer j.
%       minimize sum_i fixedCost(i)*y(i)
%              + sum_ij demand(j)*unitShippingCost(i,j)*x(i,j)
%       subject to sum_i x(i,j) = 1                 for each customer j
%                  sum_j demand(j)*x(i,j) <= capacity(i)*y(i)
%                  x(i,j) <= y(i), with x and y binary.
%
%   Distances are straight-line kilometers on a fictional local map; demand
%   and capacity are units per day. Costs are currency units per day.
%   Edit the sample data below to explore capacity and opening-cost tradeoffs.

if nargin < 1, showPlot = true; end
validateattributes(showPlot, {'logical', 'numeric'}, {'scalar', 'binary'});
if exist('intlinprog', 'file') ~= 2 || ~license('test', 'Optimization_Toolbox')
    error('FacilityLocation:MissingToolbox', ...
        'This demo requires MATLAB Optimization Toolbox (intlinprog).');
end

%% Sample data: five candidate facilities and twelve customers.
facilityXY = [10 20; 20 80; 50 50; 80 80; 90 20];
capacity = [45; 40; 50; 45; 35];
fixedCost = [1800; 1700; 2400; 1800; 1600];
customerXY = [5 15; 15 35; 10 70; 25 90; 40 35; 45 60; ...
              60 45; 65 75; 80 95; 95 70; 80 15; 95 30];
demand = [8; 12; 10; 14; 9; 11; 13; 7; 10; 12; 8; 9];
shippingRate = 2.5; % Currency per demand unit per kilometer.

nFacilities = size(facilityXY, 1);
nCustomers = size(customerXY, 1);
facilityNames = compose("F%d", (1:nFacilities)');
customerNames = compose("C%d", (1:nCustomers)');
distance = hypot(facilityXY(:,1) - customerXY(:,1)', ...
                 facilityXY(:,2) - customerXY(:,2)');
unitShippingCost = shippingRate * distance;
assignmentCost = unitShippingCost .* demand';

%% Build a sparse mixed-integer linear program.
% Pack variables as z = [y; x(:)], where x is facilities-by-customers.
% Thus all assignments for customer 1 precede those for customer 2, etc.
nAssignments = nFacilities * nCustomers;
nVariables = nFacilities + nAssignments;
objective = [fixedCost; assignmentCost(:)];
intcon = 1:nVariables;
lb = zeros(nVariables, 1);
ub = ones(nVariables, 1);

% Exactly one serving facility per customer.
Aeq = [sparse(nCustomers, nFacilities), ...
       kron(speye(nCustomers), sparse(ones(1, nFacilities)))];
beq = ones(nCustomers, 1);

% Opening a facility activates its capacity; closed facilities serve nobody.
Acapacity = [-spdiags(capacity, 0, nFacilities, nFacilities), ...
             kron(sparse(demand'), speye(nFacilities))];
% Explicit assignment-to-opening links also strengthen the LP relaxation.
Alink = [-repmat(speye(nFacilities), nCustomers, 1), speye(nAssignments)];
A = [Acapacity; Alink];
b = zeros(nFacilities + nAssignments, 1);

options = optimoptions('intlinprog', 'Display', 'off', ...
    'RelativeGapTolerance', 1e-9, 'AbsoluteGapTolerance', 1e-6, 'MaxTime', 60);
solveClock = tic;
[z, solverObjective, exitflag, output] = intlinprog( ...
    objective, intcon, A, b, Aeq, beq, lb, ub, options);
solveSeconds = toc(solveClock);
if isempty(z) || ~ismember(exitflag, [1, 2])
    error('FacilityLocation:NoSolution', ...
        'No accepted integer solution (exitflag %d): %s', exitflag, output.message);
end

%% Validate the returned decision before displaying or rounding it.
tolerance = 1e-5;
violation = max([0; A*z-b; abs(Aeq*z-beq); lb-z; z-ub; abs(z-round(z))]);
if violation > tolerance
    error('FacilityLocation:InvalidSolution', ...
        'Returned solution violates the model by %.3g.', violation);
end
decision = round(z);
open = logical(decision(1:nFacilities));
assignment = reshape(decision(nFacilities+1:end), nFacilities, nCustomers);
assignedDemand = assignment * demand;
[~, servingFacility] = max(assignment, [], 1);
servingFacility = servingFacility(:);
fixedCostPaid = fixedCost .* double(open);
customerShippingCost = sum(assignmentCost .* assignment, 1)';
openingCost = sum(fixedCostPaid);
shippingCost = sum(customerShippingCost);
totalCost = openingCost + shippingCost;
assert(abs(totalCost - solverObjective) <= tolerance * max(1, abs(solverObjective)), ...
    'FacilityLocation:CostMismatch', 'Reported costs disagree with the solver objective.');

facilities = table(facilityNames, open, capacity, assignedDemand, ...
    capacity .* double(open) - assignedDemand, fixedCostPaid, ...
    'VariableNames', {'Facility', 'Open', 'Capacity', 'AssignedDemand', ...
    'UnusedOpenCapacity', 'OpeningCost'});
customers = table(customerNames, demand, facilityNames(servingFacility), ...
    customerShippingCost, 'VariableNames', ...
    {'Customer', 'Demand', 'ServingFacility', 'ShippingCost'});

fprintf('\nCapacitated facility location: %d facilities, %d customers\n', ...
    nFacilities, nCustomers);
if exitflag == 1
    fprintf('Optimal solution within configured solver tolerances.\n');
else
    fprintf('Feasible solution; solver stopped before proving optimality.\n');
end
fprintf('Facilities opened: %d of %d\n', nnz(open), nFacilities);
fprintf('Demand served:     %.0f of %.0f units/day\n', sum(assignedDemand), sum(demand));
fprintf('Opening cost:      %10.2f per day\n', openingCost);
fprintf('Shipping cost:     %10.2f per day\n', shippingCost);
fprintf('Total cost:        %10.2f per day\n', totalCost);
fprintf('Solve time:        %.3f seconds\n\n', solveSeconds);
disp(facilities);
disp(customers);

%% Return data and the complete model for inspection or reuse.
result = struct();
result.facilities = facilities;
result.customers = customers;
result.open = open;
result.assignment = assignment;
result.openingCost = openingCost;
result.shippingCost = shippingCost;
result.totalCost = totalCost;
result.exitflag = exitflag;
result.solverOutput = output;
result.solveSeconds = solveSeconds;
result.data = struct('facilityXY', facilityXY, 'customerXY', customerXY, ...
    'capacity', capacity, 'demand', demand, 'fixedCost', fixedCost, ...
    'shippingRate', shippingRate, 'distance', distance);
result.model = struct('f', objective, 'intcon', intcon, 'A', A, 'b', b, ...
    'Aeq', Aeq, 'beq', beq, 'lb', lb, 'ub', ub, 'z', decision);
result.figure = [];

%% Plot customers, facility decisions, and serving assignments.
if showPlot
    fig = figure('Name', 'Capacitated Facility Location', 'Color', 'w');
    ax = axes('Parent', fig);
    hold(ax, 'on');
    colors = lines(nFacilities);
    for j = 1:nCustomers
        i = servingFacility(j);
        plot(ax, [facilityXY(i,1), customerXY(j,1)], ...
            [facilityXY(i,2), customerXY(j,2)], '-', ...
            'Color', colors(i,:), 'LineWidth', 1.3, 'HandleVisibility', 'off');
    end
    customerHandle = scatter(ax, customerXY(:,1), customerXY(:,2), ...
        8*demand, [0.25 0.35 0.45], 'filled', 'MarkerEdgeColor', 'w');
    closedHandle = scatter(ax, facilityXY(~open,1), facilityXY(~open,2), ...
        140, [0.55 0.55 0.55], 'x', 'LineWidth', 2);
    openHandle = scatter(ax, facilityXY(open,1), facilityXY(open,2), ...
        220, colors(open,:), 's', 'filled', 'MarkerEdgeColor', 'k');
    text(ax, customerXY(:,1)+1.2, customerXY(:,2)-2, customerNames, 'FontSize', 9);
    for i = 1:nFacilities
        label = sprintf('%s: %.0f/%.0f', facilityNames(i), assignedDemand(i), capacity(i));
        text(ax, facilityXY(i,1)+1.5, facilityXY(i,2)+3, label, 'FontWeight', 'bold');
    end
    title(ax, sprintf('Facility Location | Total cost %.2f/day | %d open', totalCost, nnz(open)));
    xlabel(ax, 'X (km)'); ylabel(ax, 'Y (km)');
    axis(ax, 'equal'); xlim(ax, [0 115]); ylim(ax, [0 110]); grid(ax, 'on');
    legend(ax, [customerHandle, openHandle, closedHandle], ...
        {'Customer (size = demand)', 'Open facility (load/capacity)', 'Closed facility'}, ...
        'Location', 'southoutside');
    result.figure = fig;
end
end
